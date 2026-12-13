import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:unity_ads_plugin/unity_ads_plugin.dart';

enum RewardedAdResult { earned, dismissed, unavailable, disabled }

/// Diagnostics belong to the request, never to the shared placement. Only
/// expose SDK enum names, not raw messages that may include request details.
class RewardedAdOutcome {
  final RewardedAdResult result;
  final String? errorCode;

  const RewardedAdOutcome(this.result) : errorCode = null;
  const RewardedAdOutcome.failed(String code)
      : result = RewardedAdResult.unavailable,
        errorCode = code;

  String withCode(String localizedMessage) =>
      errorCode == null ? localizedMessage : '$localizedMessage [$errorCode]';
}

/// Shared by recitation and signed-in standard AI. Unity routes callbacks by placement,
/// so the two entry points must never load or present concurrently.
class QuranRewardedAdService {
  static const gameId = '800527360';
  static const placementId = 'BP_Rewarded_iOS';
  static const _bridge = MethodChannel('com.ilahi.tefekkur/native_bridge');
  // Keep the original key so an existing opt-out survives the SDK migration.
  static const _preferenceKey = 'huzur_test_ads_allowed_v1';
  static const _networkTimeout = Duration(seconds: 20);
  static bool _busy = false;
  static Future<String?>? _initializing;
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

  // A null code means initialization succeeded. Share both success and
  // failure with an ad request that arrives during launch.
  static Future<String?> _initialize(bool Function() eligible) async {
    try {
      if (!await adsAllowed() || !eligible()) return 'init.ineligible';
      // ATT is independent and never changes these privacy settings.
      for (final type in PrivacyConsentType.values) {
        if (!eligible()) return 'init.ineligible';
        if (!await UnityAds.setPrivacyConsent(type, false)
            .timeout(_networkTimeout)) {
          return 'init.privacy';
        }
      }
      if (!await adsAllowed() || !eligible()) return 'init.ineligible';
      final contextual = await _bridge
          .invokeMethod<bool>('configureContextualAds')
          .timeout(_networkTimeout);
      if (contextual != true) return 'init.privacy';
      if (!eligible()) return 'init.ineligible';
      if (await UnityAds.isInitialized().timeout(_networkTimeout)) return null;
      if (!eligible()) return 'init.ineligible';
      return await _stage<String?>((finish) => UnityAds.init(
            gameId: gameId,
            testMode: false,
            onComplete: () => finish(null),
            onFailed: (error, _) => finish('init.${error.name}'),
          ));
    } on TimeoutException {
      return 'init.timeout';
    } catch (error) {
      debugPrint('Unity Ads initialization: ${error.runtimeType}');
      return 'init.failed';
    } finally {
      _initializing = null;
    }
  }

  static Future<String?> _ensureReady(bool Function() eligible) =>
      _initializing ??= _initialize(eligible);

  /// Launch performs privacy configuration and SDK initialization only.
  /// Neither an ad request nor a tracking prompt is made here.
  static Future<bool> prepare({required bool Function() stillEligible}) async {
    if (!_supported || !stillEligible()) return false;
    return await _ensureReady(stillEligible) == null;
  }

  static Future<RewardedAdOutcome> showReward({
    required bool Function() stillEligible,
  }) async {
    const unavailable = RewardedAdOutcome(RewardedAdResult.unavailable);
    const disabled = RewardedAdOutcome(RewardedAdResult.disabled);
    if (_busy || !_supported || !stillEligible()) return unavailable;
    _busy = true;
    var stage = 'init';
    try {
      if (!await adsAllowed()) return disabled;
      if (!stillEligible()) return unavailable;
      final initFailure = await _ensureReady(stillEligible);
      if (!await adsAllowed()) return disabled;
      if (!stillEligible()) return unavailable;
      if (initFailure != null) return RewardedAdOutcome.failed(initFailure);

      // A refusal or restriction does not block the ad or the reward.
      // The native bridge returns false only if it cannot present safely.
      stage = 'att';
      final ready = await _bridge
          .invokeMethod<bool>('prepareRewardedAdAttribution')
          .timeout(const Duration(minutes: 1));
      if (ready != true) return const RewardedAdOutcome.failed('att.inactive');
      if (!await adsAllowed()) return disabled;
      if (!stillEligible()) return unavailable;

      stage = 'load';
      final loadFailure = await _stage<String?>((finish) => UnityAds.load(
            placementId: placementId,
            onComplete: (id) =>
                finish(id == placementId ? null : 'load.placement'),
            onFailed: (_, error, __) => finish('load.${error.name}'),
          ));
      if (!await adsAllowed()) return disabled;
      if (!stillEligible()) return unavailable;
      if (loadFailure != null) return RewardedAdOutcome.failed(loadFailure);

      stage = 'show';
      final outcome = await _stage<RewardedAdOutcome>(
        (finish) => UnityAds.showVideoAd(
          placementId: placementId,
          onComplete: (id) => finish(id == placementId
              ? const RewardedAdOutcome(RewardedAdResult.earned)
              : const RewardedAdOutcome.failed('show.placement')),
          onSkipped: (_) =>
              finish(const RewardedAdOutcome(RewardedAdResult.dismissed)),
          onFailed: (_, error, __) =>
              finish(RewardedAdOutcome.failed('show.${error.name}')),
        ),
        timeout: const Duration(minutes: 3),
      );
      if (!await adsAllowed()) return disabled;
      return stillEligible() ? outcome : unavailable;
    } on TimeoutException {
      return RewardedAdOutcome.failed('$stage.timeout');
    } catch (error) {
      debugPrint('Unity rewarded video: ${error.runtimeType}');
      return RewardedAdOutcome.failed('$stage.failed');
    } finally {
      _busy = false;
    }
  }
}
