import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:google_mobile_ads/google_mobile_ads.dart';

/// Internal TestFlight only: Google's dedicated sample rewarded unit.
/// No production ad IDs, user identifiers, or content targeting are accepted.
class QuranRewardedAdService {
  static const String _iosTestUnit =
      'ca-app-pub-3940256099942544/1712485313';
  static bool _busy = false;
  static bool _initialized = false;

  static Future<bool> showTestReward() async {
    if (_busy || kIsWeb || defaultTargetPlatform != TargetPlatform.iOS) {
      return false;
    }
    _busy = true;
    RewardedAd? ad;
    try {
      if (!_initialized) {
        await MobileAds.instance.updateRequestConfiguration(
          RequestConfiguration(
            maxAdContentRating: MaxAdContentRating.g,
            ageRestrictedTreatment: AgeRestrictedTreatment.child,
          ),
        );
        await MobileAds.instance.initialize();
        _initialized = true;
      }
      final loaded = Completer<RewardedAd?>();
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
      );
      ad = await loaded.future.timeout(
        const Duration(seconds: 20),
        onTimeout: () {
          if (!loaded.isCompleted) loaded.complete(null);
          return null;
        },
      );
      if (ad == null) return false;
      final closed = Completer<bool>();
      var earned = false;
      ad.fullScreenContentCallback = FullScreenContentCallback(
        onAdDismissedFullScreenContent: (_) {
          if (!closed.isCompleted) closed.complete(earned);
        },
        onAdFailedToShowFullScreenContent: (_, __) {
          if (!closed.isCompleted) closed.complete(false);
        },
      );
      await ad.show(onUserEarnedReward: (_, __) => earned = true);
      return await closed.future;
    } catch (_) {
      return false;
    } finally {
      try {
        await ad?.dispose();
      } catch (_) {}
      _busy = false;
    }
  }
}
