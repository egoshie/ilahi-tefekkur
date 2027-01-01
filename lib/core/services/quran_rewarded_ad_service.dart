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

/// All entry points use a single placement and an exclusive presentation lock.
/// The SDK receives no feature, profile, account or content metadata.
class QuranRewardedAdService {
  static const gameId = '800527360';
  static const placementId = 'BP_Rewarded_iOS';
  static bool get isAndroid => defaultTargetPlatform == TargetPlatform.android;
  static String get activeGameId => isAndroid ? '800559416' : gameId;
  static String get activePlacementId =>
      isAndroid ? 'Rewarded_Android' : placementId;
  static const _bridge = MethodChannel('com.ilahi.tefekkur/native_bridge');
  // Keep the original key so an existing opt-out survives the SDK migration.
  static const _preferenceKey = 'huzur_test_ads_allowed_v1';
  static const _networkTimeout = Duration(seconds: 20);
  static bool _busy = false;
  static int _epoch = 0;
  static void invalidateSession() => _epoch++;

  static Future<bool> report() async {
    try {
      return await _bridge
              .invokeMethod<bool>('reportRewarded')
              .timeout(const Duration(seconds: 8)) ==
          true;
    } catch (_) {
      return false;
    }
  }

  static Future<String?>? _initializing;
  static bool get _supported =>
      !kIsWeb && (defaultTargetPlatform == TargetPlatform.iOS || isAndroid);

  static bool _saving = false;
  static bool _uncertain = false;

  static Future<bool> adsAllowed() async {
    if (_saving) return false;
    final prefs =
        await SharedPreferences.getInstance().timeout(_networkTimeout);
    if (_uncertain) {
      // setBool updates the cache even when persistence failed.
      await prefs.reload().timeout(_networkTimeout);
      _uncertain = false;
    }
    return !_saving && (prefs.getBool(_preferenceKey) ?? true);
  }

  static Future<void> setAdsAllowed(bool value) async {
    if (_saving) throw StateError('Preference change in progress');
    _saving = true;
    if (!value) invalidateSession();
    try {
      final prefs =
          await SharedPreferences.getInstance().timeout(_networkTimeout);
      if (!await prefs
          .setBool(_preferenceKey, value)
          .timeout(_networkTimeout)) {
        throw StateError('Could not persist ad preference');
      }
      _uncertain = false;
    } catch (_) {
      _uncertain = true;
      rethrow;
    } finally {
      _saving = false;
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
  // failure with an ad request that arrives during initialization.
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
            gameId: activeGameId,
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

  /// Privacy configuration and SDK initialization only.
  /// Neither an ad request nor a tracking prompt is made here.
  static Future<bool> prepare({required bool Function() stillEligible}) async {
    if (!_supported || !stillEligible()) return false;
    return await _ensureReady(stillEligible) == null;
  }

  static Future<RewardedAdOutcome> showReward({
    required bool Function() stillEligible,
    bool Function()? readyToPresent,
    Future<String> Function()? reservePin,
    Future<void> Function(String sid,bool started)? pinPresentation,
  }) async {
    const unavailable = RewardedAdOutcome(RewardedAdResult.unavailable);
    const disabled = RewardedAdOutcome(RewardedAdResult.disabled);
    if (_busy || !_supported || !stillEligible()) return unavailable;
    final session = _epoch;
    bool eligible() => session == _epoch && stillEligible();
    // ATT can briefly suspend the app. On resume the dashboard refreshes
    // StoreKit. Wait for a confirmed free user before each SDK operation.
    Future<bool> readyForAd() async {
      for (var i = 0; i < 40 && eligible(); i++) {
        if (readyToPresent == null || readyToPresent()) return true;
        await Future<void>.delayed(const Duration(milliseconds: 150));
      }
      return false;
    }

    _busy = true;
    var stage = 'init';
    const events = MethodChannel('com.ilahi.tefekkur/pin_presentation');
    String? pending;
    bool handedOff=false, started=false;
    Future<void> record(bool value) async {
      final sid=pending;
      if (sid==null || pinPresentation==null || (!value && started)) return;
      if(value) started=true;
      try {
        await pinPresentation(sid,value).timeout(const Duration(seconds:5));
      } catch (_) {
        // The signed provider callback can also commit a start. Never mint a reward.
      }
    }
    try {
      if (!await adsAllowed()) return disabled;
      if (!await readyForAd() || !eligible()) return unavailable;
      final initFailure = await _ensureReady(eligible);
      if (!await adsAllowed()) return disabled;
      if (!eligible()) return unavailable;
      if (initFailure != null) return RewardedAdOutcome.failed(initFailure);

      // A refusal or restriction does not block the ad or the reward.
      // The native bridge returns false only if it cannot present safely.
      stage = 'att';
      final ready = await _bridge
          .invokeMethod<bool>('prepareRewardedAdAttribution')
          .timeout(const Duration(minutes: 1));
      if (ready != true) return const RewardedAdOutcome.failed('att.inactive');
      if (!await adsAllowed()) return disabled;
      if (!eligible()) return unavailable;

      if (!await readyForAd() || !eligible()) return unavailable;
      stage = 'load';
      final loaded = await _bridge
          .invokeMethod<String>('loadRewarded', activePlacementId)
          .timeout(_networkTimeout + const Duration(seconds: 2));
      if (!await adsAllowed()) return disabled;
      if (!eligible()) return unavailable;
      if (loaded != 'loaded') {
        return RewardedAdOutcome.failed('load.${_code(loaded)}');
      }

      if (!await readyForAd() || !eligible()) return unavailable;
      final pinRewardToken = await reservePin?.call();
      pending=pinRewardToken;
      if (reservePin != null &&
          (pinRewardToken == null ||
              !RegExp(r'^[a-f0-9]{48}$').hasMatch(pinRewardToken) ||
              !await adsAllowed() ||
              !await readyForAd() ||
              !eligible())) {
        return unavailable;
      }
      if(pinPresentation!=null && pinRewardToken!=null){
        events.setMethodCallHandler((call) async {
          if(call.method=='started' && call.arguments==pinRewardToken) await record(true);
        });
      }
      stage = 'show';
      handedOff=true;
      final shown = await (pinRewardToken == null
              ? _bridge.invokeMethod<String>('showRewarded', activePlacementId)
              : _bridge.invokeMethod<String>('showRewardedPin', {
                  'placement': activePlacementId,
                  'token': pinRewardToken,
                }))
          .timeout(const Duration(minutes: 3, seconds: 2));
      if(pinPresentation!=null){
        if(shown=='earned'||shown=='skipped'||shown=='startedFailure'||started){
          await record(true);
        }else if(shown!='timeout'){
          await record(false);
        }
      }
      if (!await adsAllowed()) return disabled;
      if (!eligible()) return unavailable;
      // A pending catalog/entitlements refresh must not discard a completed
      // view. Identity, permission and actual Premium status still apply.
      return switch (shown) {
        'earned' => const RewardedAdOutcome(RewardedAdResult.earned),
        'skipped' => const RewardedAdOutcome(RewardedAdResult.dismissed),
        _ => RewardedAdOutcome.failed('show.${_code(shown)}'),
      };
    } on TimeoutException {
      return RewardedAdOutcome.failed('$stage.timeout');
    } catch (error) {
      debugPrint('Unity rewarded video: ${error.runtimeType}');
      return RewardedAdOutcome.failed('$stage.failed');
    } finally {
      if(pinPresentation!=null) {
        events.setMethodCallHandler(null);
        if(!handedOff) await record(false);
      }
      _busy = false;
    }
  }

  static String _code(String? value) =>
      value != null && RegExp(r'^[a-zA-Z0-9_]{1,24}$').hasMatch(value)
          ? value
          : 'failed';
}
