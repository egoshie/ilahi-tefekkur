import 'dart:async';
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
  Completer<String>? delayedShow;
  const native = MethodChannel('com.ilahi.tefekkur/native_bridge');
  final calls = <String>[];
  final privacy = <String, bool>{};
  late bool eligible, ready, initialized, metadataAccepted;
  late String initEvent, loadEvent, showEvent, callbackId;
  var disableOnLoad = false;
  var switchAccount = false;
  var refreshing = false;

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
    refreshing = false;
    delayedShow = null;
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
      if (call.method == 'loadRewarded' || call.method == 'showRewarded') {
        // A Swift request has its own single FlutterResult. Only the placement
        // crosses the channel, never the owner, selection, or question.
        if (call.arguments != placement) {
          throw StateError('Unexpected SDK input');
        }
        calls.add(call.arguments as String);
        if (call.method == 'loadRewarded') {
          if (disableOnLoad) await QuranRewardedAdService.setAdsAllowed(false);
          if (loadEvent.isEmpty) return Completer<String>().future;
          if (callbackId != placement) return 'placement';
          return loadEvent == 'loadComplete' ? 'loaded' : 'noFill';
        }
        if (switchAccount) eligible = false;
        if (delayedShow != null) return delayedShow!.future;
        if (showEvent.isEmpty) return Completer<String>().future;
        return switch (showEvent) {
          'showComplete' => 'earned',
          'showSkipped' => 'skipped',
          _ => 'notReady'
        };
      }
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
    expect(calls, isNot(contains('loadRewarded')));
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
          'loadRewarded',
          placement,
          'showRewarded',
          placement
        ]));
    expect(calls.where((v) => v == 'showRewarded'), hasLength(1));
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
    expect(calls, isNot(contains('loadRewarded')));
  });
  test('skip, no fill and presentation errors never unlock and allow retry',
      () async {
    loadEvent = 'loadFailed';
    expect(await request(), RewardedAdResult.unavailable);
    expect(calls, isNot(contains('showRewarded')));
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
    expect(calls, isNot(contains('showRewarded')));
    disableOnLoad = false;
    await QuranRewardedAdService.setAdsAllowed(true);
    switchAccount = true;
    expect(await request(), RewardedAdResult.unavailable);
  });
  testWidgets('a late completion cannot answer another show or a new session',
      (t) async {
    final old = delayedShow = Completer<String>();
    final first = request();
    await t.pump();
    await t.pump(const Duration(minutes: 4));
    expect(await first, RewardedAdResult.unavailable);
    final current = delayedShow = Completer<String>();
    final second = request();
    await t.pump();
    old.complete('earned');
    await t.pump();
    current.complete('skipped');
    await t.pump();
    expect(await second, RewardedAdResult.dismissed);
    final change = delayedShow = Completer<String>();
    final third = request();
    await t.pump();
    QuranRewardedAdService.invalidateSession();
    change.complete('earned');
    await t.pump();
    expect(await third, RewardedAdResult.unavailable);
    debugDefaultTargetPlatformOverride = null;
  });

  testWidgets('StoreKit refresh blocks load but cannot erase a completed view',
      (t) async {
    final completion = delayedShow = Completer<String>();
    refreshing = true;
    final request = QuranRewardedAdService.showReward(
        stillEligible: () => eligible, readyToPresent: () => !refreshing);
    await t.pump();
    expect(calls, isEmpty);
    refreshing = false;
    await t.pump(const Duration(milliseconds: 160));
    expect(calls, contains('showRewarded'));
    refreshing = true;
    completion.complete('earned');
    await t.pump();
    expect((await request).result, RewardedAdResult.earned);
    debugDefaultTargetPlatformOverride = null;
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
