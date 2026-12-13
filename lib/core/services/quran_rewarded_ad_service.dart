import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:google_mobile_ads/google_mobile_ads.dart';
import 'package:shared_preferences/shared_preferences.dart';

enum QuranTestAdResult { earned, dismissed, unavailable, disabled }

class QuranRewardedAdService {
  static const String _iosRewardedUnit =
      'ca-app-pub-7831163932493310/2508915009';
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

  static Future<bool>? _pendingUpdate;

  static bool get _supported =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.iOS;

  // Launch, preferences and an ad request can overlap. Only one update may run.
  static Future<bool> _updateConsent() => _pendingUpdate ??=
      _requestUpdate().whenComplete(() => _pendingUpdate = null);

  static Future<bool> _requestUpdate() async {
    final consent = ConsentInformation.instance;
    final updated = Completer<bool>();
    consent.requestConsentInfoUpdate(
      ConsentRequestParameters(),
      () => updated.complete(true),
      (_) => updated.complete(false),
    );
    return updated.future
        .timeout(const Duration(seconds: 20), onTimeout: () => false);
  }

  // A status refresh must never present a form or initialize ads on startup.
  static Future<void> preparePrivacyOptions() async {
    if (!_supported || _busy) return;
    try {
      if (await testAdsAllowed() && !_busy) await _updateConsent();
    } catch (_) {
      // Retry when the user opens preferences or requests a reward.
    }
  }

  static Future<PrivacyOptionsRequirementStatus> privacyOptionsStatus() async {
    if (!_supported) return PrivacyOptionsRequirementStatus.notRequired;
    try {
      final refreshed = !_busy && await _updateConsent();
      final status = await ConsentInformation.instance
          .getPrivacyOptionsRequirementStatus()
          .timeout(const Duration(seconds: 10));
      // Preserve a required entry point even when the network is offline.
      return refreshed || status == PrivacyOptionsRequirementStatus.required
          ? status
          : PrivacyOptionsRequirementStatus.unknown;
    } catch (_) {
      return PrivacyOptionsRequirementStatus.unknown;
    }
  }

  static Future<bool> showPrivacyOptionsForm() async {
    if (!_supported || _busy) return false;
    _busy = true;
    try {
      var success = false;
      await ConsentForm.showPrivacyOptionsForm((error) {
        success = error == null;
      });
      return success;
    } catch (_) {
      return false;
    } finally {
      _busy = false;
    }
  }

  static Future<bool> _canRequestAds() async {
    if (!await _updateConsent()) return false;

    // Let the user finish the form without an ad-loading timeout.
    var formSucceeded = false;
    await ConsentForm.loadAndShowConsentFormIfRequired((error) {
      formSucceeded = error == null;
    });
    if (!formSucceeded) return false;
    return ConsentInformation.instance
        .canRequestAds()
        .timeout(const Duration(seconds: 20));
  }

  static Future<QuranTestAdResult> showReward(
      {required bool Function() stillEligible}) async {
    // Consent, loading and presentation are asynchronous. Do not carry a reward
    // across a sign-in, subscription change or closed screen.
    if (_busy || !_supported || !stillEligible()) {
      return QuranTestAdResult.unavailable;
    }
    _busy = true;
    RewardedAd? ad;
    try {
      if (!await testAdsAllowed()) return QuranTestAdResult.disabled;
      if (!await _canRequestAds()) return QuranTestAdResult.unavailable;
      if (!await testAdsAllowed()) return QuranTestAdResult.disabled;
      if (!stillEligible()) return QuranTestAdResult.unavailable;
      if (!_initialized) {
        await MobileAds.instance.updateRequestConfiguration(
          RequestConfiguration(
            maxAdContentRating: MaxAdContentRating.g,
            ageRestrictedTreatment: AgeRestrictedTreatment.child,
          ),
        );
        await MobileAds.instance
            .initialize()
            .timeout(const Duration(seconds: 15));
        _initialized = true;
      }
      if (!stillEligible()) return QuranTestAdResult.unavailable;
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
      if (!stillEligible()) return QuranTestAdResult.unavailable;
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
          if (!closed.isCompleted) {
            closed.complete(QuranTestAdResult.unavailable);
          }
        },
      );
      await ad.show(onUserEarnedReward: (_, __) => earned = true);
      final result = await closed.future.timeout(const Duration(minutes: 5),
          onTimeout: () => QuranTestAdResult.unavailable);
      return stillEligible() ? result : QuranTestAdResult.unavailable;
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
