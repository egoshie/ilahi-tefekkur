import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:google_mobile_ads/google_mobile_ads.dart';
import 'package:shared_preferences/shared_preferences.dart';

enum QuranTestAdResult { earned, dismissed, unavailable, disabled }

class QuranRewardedAdService {
  static const String _iosRewardedUnit =
      'ca-app-pub-9880636603604206/5139606910';
  static const String _preferenceKey = 'huzur_test_ads_allowed_v1';
  static bool _busy = false;
  static bool _initialized = false;

  static Future<bool> testAdsAllowed() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool(_preferenceKey) ?? true;
  }

  static Future<void> setTestAdsAllowed(bool value) async {
    final prefs = await SharedPreferences.getInstance();
    if (!await prefs.setBool(_preferenceKey, value)) {
      throw StateError('Reklam tercihi kaydedilemedi.');
    }
  }

  static Future<bool> _canRequestAds() async {
    final consent = ConsentInformation.instance;
    final updated = Completer<bool>();
    consent.requestConsentInfoUpdate(
      ConsentRequestParameters(),
      () => updated.complete(true),
      (_) => updated.complete(false),
    );
    if (!await updated.future.timeout(const Duration(seconds: 20))) return false;

    // Let the user finish the form without an ad-loading timeout.
    var formSucceeded = false;
    await ConsentForm.loadAndShowConsentFormIfRequired((error) {
      formSucceeded = error == null;
    });
    if (!formSucceeded) return false;
    return consent.canRequestAds().timeout(const Duration(seconds: 20));
  }

  static Future<QuranTestAdResult> showTestReward() async {
    if (_busy || kIsWeb || defaultTargetPlatform != TargetPlatform.iOS) {
      return QuranTestAdResult.unavailable;
    }
    _busy = true;
    RewardedAd? ad;
    try {
      if (!await testAdsAllowed()) return QuranTestAdResult.disabled;
      if (!await _canRequestAds()) return QuranTestAdResult.unavailable;
      if (!_initialized) {
        await MobileAds.instance.updateRequestConfiguration(
          RequestConfiguration(
            maxAdContentRating: MaxAdContentRating.g,
            ageRestrictedTreatment: AgeRestrictedTreatment.child,
          ),
        );
        await MobileAds.instance.initialize().timeout(const Duration(seconds: 15));
        _initialized = true;
      }
      final loaded = Completer<RewardedAd?>();
      try {
        await RewardedAd.load(
          adUnitId: _iosRewardedUnit,
          request: const AdRequest(nonPersonalizedAds: true),
          rewardedAdLoadCallback: RewardedAdLoadCallback(
            onAdLoaded: (value) {
              if (loaded.isCompleted) {
                unawaited(value.dispose());
              } else {
                loaded.complete(value);
              }
            },
            onAdFailedToLoad: (_) {
              if (!loaded.isCompleted) loaded.complete(null);
            },
          ),
        ).timeout(const Duration(seconds: 20));
        ad = await loaded.future.timeout(
          const Duration(seconds: 20),
          onTimeout: () {
            if (!loaded.isCompleted) loaded.complete(null);
            return null;
          },
        );
      } catch (_) {
        if (!loaded.isCompleted) {
          loaded.complete(null);
        } else {
          final unused = await loaded.future;
          await unused?.dispose();
        }
        return QuranTestAdResult.unavailable;
      }
      if (ad == null) return QuranTestAdResult.unavailable;
      if (!await testAdsAllowed()) return QuranTestAdResult.disabled;
      final closed = Completer<QuranTestAdResult>();
      var earned = false;
      ad.fullScreenContentCallback = FullScreenContentCallback(
        onAdDismissedFullScreenContent: (_) {
          if (!closed.isCompleted) {
            closed.complete(earned
                ? QuranTestAdResult.earned
                : QuranTestAdResult.dismissed);
          }
        },
        onAdFailedToShowFullScreenContent: (_, __) {
          if (!closed.isCompleted) closed.complete(QuranTestAdResult.unavailable);
        },
      );
      await ad.show(onUserEarnedReward: (_, __) => earned = true);
      return await closed.future;
    } catch (_) {
      return QuranTestAdResult.unavailable;
    } finally {
      try {
        await ad?.dispose();
      } catch (_) {}
      _busy = false;
    }
  }
}
