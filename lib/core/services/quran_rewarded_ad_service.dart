import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:google_mobile_ads/google_mobile_ads.dart';
import 'package:shared_preferences/shared_preferences.dart';

enum QuranTestAdResult { earned, dismissed, unavailable, disabled }

/// Internal development only. Uses Google's sample ID, never a publisher ID.
/// Local opt-out is additional protection; it is not a production CMP.
class QuranRewardedAdService {
  static const String _iosTestUnit =
      'ca-app-pub-3940256099942544/1712485313';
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

  static Future<QuranTestAdResult> showTestReward() async {
    if (_busy || kIsWeb || defaultTargetPlatform != TargetPlatform.iOS) {
      return QuranTestAdResult.unavailable;
    }
    _busy = true;
    RewardedAd? ad;
    try {
      if (!await testAdsAllowed()) return QuranTestAdResult.disabled;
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
          adUnitId: _iosTestUnit,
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
