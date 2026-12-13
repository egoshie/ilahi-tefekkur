import 'dart:ui' show Locale;

import 'package:flutter/foundation.dart';
import 'package:ilahi_tefekkur/l10n/language.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ilahi_tefekkur/core/services/quran_rewarded_ad_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  const unity = MethodChannel('com.rebeloid.unity_ads');
  const placement = 'BP_Rewarded_iOS';
  const video = MethodChannel('com.rebeloid.unity_ads/videoAd_$placement');
  const native = MethodChannel('com.ilahi.tefekkur/native_bridge');
  final calls = <String>[];
  final privacy = <String, bool>{};
  late bool eligible, ready, initialized, metadataAccepted;
  late String initEvent, loadEvent, showEvent, callbackId;
  var disableOnLoad = false;
  var switchAccount = false;

  Future<void> callback(MethodChannel channel, String method) async {
    if (method.isEmpty) return;
    await messenger.handlePlatformMessage(
        channel.name,
        channel.codec.encodeMethodCall(MethodCall(method, {
          'placementId': callbackId,
          'errorCode': switch (method) {
            'initFailed' => 'invalidArgument',
            'showFailed' => 'notReady',
            _ => 'noFill',
          },
          'errorMessage': 'No video available',
        })),
        null);
  }

  setUp(() {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    SharedPreferences.setMockInitialValues({});
    calls.clear();
    privacy.clear();
    eligible = ready = metadataAccepted = true;
    initialized = disableOnLoad = switchAccount = false;
    initEvent = 'initComplete';
    loadEvent = 'loadComplete';
    showEvent = 'showComplete';
    callbackId = placement;
    messenger.setMockMethodCallHandler(native, (call) async {
      calls.add(call.method);
      return call.method == 'configureContextualAds' || ready;
    });
    messenger.setMockMethodCallHandler(unity, (call) async {
      calls.add(call.method);
      switch (call.method) {
        case 'privacyConsent_set':
          privacy[call.arguments['privacyConsent_type']] =
              call.arguments['privacyConsent_value'];
          return metadataAccepted;
        case 'isInitialized':
          return initialized;
        case 'init':
          calls
              .add('${call.arguments["gameId"]}:${call.arguments["testMode"]}');
          await callback(unity, initEvent);
          initialized = initEvent == 'initComplete';
          break;
        case 'load':
          calls.add(call.arguments['placementId']);
          if (disableOnLoad) await QuranRewardedAdService.setAdsAllowed(false);
          await callback(video, loadEvent);
          break;
        case 'showVideo':
          calls.add(call.arguments['placementId']);
          if (switchAccount) eligible = false;
          await callback(video, showEvent);
          if (showEvent == 'showSkipped') await callback(video, 'showComplete');
          break;
      }
      return true;
    });
  });
  tearDown(() {
    messenger.setMockMethodCallHandler(unity, null);
    messenger.setMockMethodCallHandler(native, null);
    debugDefaultTargetPlatformOverride = null;
  });
  Future<bool> launch() =>
      QuranRewardedAdService.prepare(stillEligible: () => eligible);
  Future<RewardedAdOutcome> detailedRequest() =>
      QuranRewardedAdService.showReward(stillEligible: () => eligible);
  Future<RewardedAdResult> request() async => (await detailedRequest()).result;

  test('concurrent startup initializes production once without ATT or load',
      () async {
    expect(await Future.wait([launch(), launch()]), everyElement(isTrue));
    expect(privacy,
        {'ageGate': false, 'gdpr': false, 'ccpa': false, 'pipl': false});
    expect(calls, containsAllInOrder(['configureContextualAds', 'init']));
    expect(calls.where((e) => e == '800527360:false'), hasLength(1));
    expect(calls, isNot(contains('load')));
    expect(calls, isNot(contains('prepareRewardedAdAttribution')));
  });
  test('premium and existing opt-out skip both SDK and ATT', () async {
    eligible = false;
    expect(await launch(), isFalse);
    expect(await request(), RewardedAdResult.unavailable);
    eligible = true;
    SharedPreferences.setMockInitialValues(
        {'huzur_test_ads_allowed_v1': false});
    expect(await launch(), isFalse);
    expect(await request(), RewardedAdResult.disabled);
    expect(calls, isEmpty);
  });
  test('only the matching completed placement pays, no concurrent ad',
      () async {
    final first = request();
    expect(await request(), RewardedAdResult.unavailable);
    expect(await first, RewardedAdResult.earned);
    expect(
        calls,
        containsAllInOrder([
          '800527360:false',
          'prepareRewardedAdAttribution',
          'load',
          placement,
          'showVideo',
          placement
        ]));
    expect(calls.where((v) => v == 'showVideo'), hasLength(1));
    callbackId = 'another';
    expect(await request(), RewardedAdResult.unavailable);
  });
  test(
      'privacy failure, failed initialization or inactive app stops before load',
      () async {
    metadataAccepted = false;
    expect(await request(), RewardedAdResult.unavailable);
    expect(calls, isNot(contains('init')));
    metadataAccepted = true;
    initEvent = 'initFailed';
    expect(await request(), RewardedAdResult.unavailable);
    expect(calls, isNot(contains('prepareRewardedAdAttribution')));
    initEvent = 'initComplete';
    ready = false;
    expect(await request(), RewardedAdResult.unavailable);
    expect(calls, isNot(contains('load')));
  });
  test('skip, no fill and presentation errors never unlock and allow retry',
      () async {
    loadEvent = 'loadFailed';
    expect(await request(), RewardedAdResult.unavailable);
    expect(calls, isNot(contains('showVideo')));
    loadEvent = 'loadComplete';
    showEvent = 'showSkipped';
    expect(await request(), RewardedAdResult.dismissed);
    showEvent = 'showFailed';
    expect(await request(), RewardedAdResult.unavailable);
    showEvent = 'showComplete';
    expect(await request(), RewardedAdResult.earned);
  });
  test('a failed init, load or show carries its own short code in all locales',
      () async {
    initEvent = 'initFailed';
    expect((await detailedRequest()).errorCode, 'init.invalidArgument');
    initEvent = 'initComplete';
    loadEvent = 'loadFailed';
    final noFill = await detailedRequest();
    loadEvent = 'loadComplete';
    showEvent = 'showFailed';
    final notReady = await detailedRequest();
    for (final lang in ['tr', 'en', 'ar']) {
      final t = lookupAppLocalizations(Locale(lang));
      for (final message in [
        t.adUnavailableTapListenToTry,
        t.aiAdUnavailable
      ]) {
        expect(noFill.withCode(message), '$message [load.noFill]');
        expect(notReady.withCode(message), '$message [show.notReady]');
      }
    }
    showEvent = 'showSkipped';
    final skipped = await detailedRequest();
    expect(skipped.withCode('Skipped'), 'Skipped');
    showEvent = 'showComplete';
    final earned = await detailedRequest();
    expect(earned.result, RewardedAdResult.earned);
    expect(earned.errorCode, isNull);
  });

  test('preference or user changes invalidate an in-flight reward', () async {
    disableOnLoad = true;
    expect(await request(), RewardedAdResult.disabled);
    expect(calls, isNot(contains('showVideo')));
    disableOnLoad = false;
    await QuranRewardedAdService.setAdsAllowed(true);
    switchAccount = true;
    expect(await request(), RewardedAdResult.unavailable);
  });
  testWidgets('missing callbacks time out and release the placement',
      (t) async {
    for (final stage in ['init', 'load', 'show']) {
      initialized = false;
      initEvent = stage == 'init' ? '' : 'initComplete';
      loadEvent = stage == 'load' ? '' : 'loadComplete';
      showEvent = stage == 'show' ? '' : 'showComplete';
      final result = detailedRequest();
      await t.pump();
      await t.pump(const Duration(minutes: 4));
      final outcome = await result;
      expect(outcome.result, RewardedAdResult.unavailable);
      expect(outcome.errorCode, '$stage.timeout');
    }
    showEvent = 'showComplete';
    expect(await request(), RewardedAdResult.earned);
    debugDefaultTargetPlatformOverride = null;
  });
}
