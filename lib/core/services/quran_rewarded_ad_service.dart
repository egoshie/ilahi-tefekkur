import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:unity_ads_plugin/unity_ads_plugin.dart';

enum RewardedAdResult { earned, dismissed, unavailable, disabled }

/// Shared by recitation and guest AI. Unity routes callbacks by placement,
/// so the two entry points must never load or present concurrently.
class QuranRewardedAdService {
  static const gameId = '800527360';
  static const placementId = 'BP_Ödüllü_iOS';
  static const _bridge = MethodChannel('com.ilahi.tefekkur/native_bridge');
  // Keep the original key so an existing opt-out survives the SDK migration.
  static const _preferenceKey = 'huzur_test_ads_allowed_v1';
  static const _networkTimeout = Duration(seconds: 20);
  static bool _busy = false;
  static Future<bool>? _initializing;
  static bool get _supported =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.iOS;

  static Future<bool> adsAllowed() async {
    final prefs =
        await SharedPreferences.getInstance().timeout(_networkTimeout);
    return prefs.getBool(_preferenceKey) ?? true;
  }

  static Future<void> setAdsAllowed(bool value) async {
    final prefs =
        await SharedPreferences.getInstance().timeout(_networkTimeout);
    if (!await prefs.setBool(_preferenceKey, value).timeout(_networkTimeout)) {
      throw StateError('Could not persist ad preference');
    }
  }

  // A successful method-channel return only acknowledges the request.
  // Wait for its terminal SDK callback, ignoring duplicate or late results.
  static Future<T> _stage<T>(
    Future<void> Function(void Function(T) finish) start, {
    Duration timeout = _networkTimeout,
  }) {
    final done = Completer<T>();
    void finish(T value) {
      if (!done.isCompleted) done.complete(value);
    }

    return start(finish).then((_) => done.future).timeout(timeout);
  }

  static Future<bool> _initialize(bool Function() eligible) async {
    try {
      if (!await adsAllowed() || !eligible()) return false;
      // No personalized processing, sale/sharing or adult age assertion.
      // ATT is independent and never changes these privacy settings.
      for (final type in PrivacyConsentType.values) {
        if (!eligible() ||
            !await UnityAds.setPrivacyConsent(type, false)
                .timeout(_networkTimeout)) {
          return false;
        }
      }
      if (!await adsAllowed() || !eligible()) return false;
      final contextual = await _bridge
          .invokeMethod<bool>('configureContextualAds')
          .timeout(_networkTimeout);
      if (contextual != true || !eligible()) return false;
      if (await UnityAds.isInitialized().timeout(_networkTimeout)) return true;
      if (!eligible()) return false;
      return await _stage<bool>((finish) => UnityAds.init(
            gameId: gameId,
            testMode: false,
            onComplete: () => finish(true),
            onFailed: (_, __) => finish(false),
          ));
    } catch (error) {
      debugPrint('Unity Ads initialization: ${error.runtimeType}');
      return false;
    } finally {
      _initializing = null;
    }
  }

  /// Launch performs privacy configuration and SDK initialization only.
  /// Neither an ad request nor a tracking prompt is made here.
  static Future<bool> prepare({required bool Function() stillEligible}) {
    if (!_supported || !stillEligible()) return Future.value(false);
    return _initializing ??= _initialize(stillEligible);
  }

  static Future<RewardedAdResult> showReward({
    required bool Function() stillEligible,
  }) async {
    const unavailable = RewardedAdResult.unavailable;
    if (_busy || !_supported || !stillEligible()) return unavailable;
    _busy = true;
    try {
      if (!await adsAllowed()) return RewardedAdResult.disabled;
      if (!await prepare(stillEligible: stillEligible) || !stillEligible()) {
        return unavailable;
      }
      if (!await adsAllowed()) return RewardedAdResult.disabled;
      if (!stillEligible()) return unavailable;
      // A refusal or restriction does not block the ad or the reward.
      // The native bridge returns false only if it cannot present safely.
      final ready = await _bridge
          .invokeMethod<bool>('prepareRewardedAdAttribution')
          .timeout(const Duration(minutes: 1));
      if (ready != true || !stillEligible()) return unavailable;
      if (!await adsAllowed()) return RewardedAdResult.disabled;
      if (!stillEligible()) return unavailable;
      final loaded = await _stage<bool>((finish) => UnityAds.load(
            placementId: placementId,
            onComplete: (id) => finish(id == placementId),
            onFailed: (_, __, ___) => finish(false),
          ));
      if (!loaded || !stillEligible()) return unavailable;
      if (!await adsAllowed()) return RewardedAdResult.disabled;
      if (!stillEligible()) return unavailable;
      final result = await _stage<RewardedAdResult>(
        (finish) => UnityAds.showVideoAd(
          placementId: placementId,
          onComplete: (id) =>
              finish(id == placementId ? RewardedAdResult.earned : unavailable),
          onSkipped: (_) => finish(RewardedAdResult.dismissed),
          onFailed: (_, __, ___) => finish(unavailable),
        ),
        timeout: const Duration(minutes: 3),
      );
      if (!await adsAllowed()) return RewardedAdResult.disabled;
      return stillEligible() ? result : unavailable;
    } catch (error) {
      debugPrint('Unity rewarded video: ${error.runtimeType}');
      return unavailable;
    } finally {
      _busy = false;
    }
  }
}
