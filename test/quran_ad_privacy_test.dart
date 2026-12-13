import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_mobile_ads/google_mobile_ads.dart';
import 'package:ilahi_tefekkur/core/services/quran_rewarded_ad_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Consent extends Fake implements ConsentInformation {
  PrivacyOptionsRequirementStatus status =
      PrivacyOptionsRequirementStatus.required;
  int updates = 0;
  int permissionChecks = 0;
  bool updateFails = false;

  @override
  void requestConsentInfoUpdate(
    ConsentRequestParameters params,
    OnConsentInfoUpdateSuccessListener success,
    OnConsentInfoUpdateFailureListener failure,
  ) {
    updates++;
    if (updateFails) {
      failure(FormError(errorCode: 1, message: 'offline'));
    } else {
      success();
    }
  }

  @override
  Future<PrivacyOptionsRequirementStatus>
      getPrivacyOptionsRequirementStatus() async => status;

  @override
  Future<bool> canRequestAds() async {
    permissionChecks++;
    return false;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final original = ConsentInformation.instance;
  const channel = MethodChannel('plugins.flutter.io/google_mobile_ads/ump');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  const options = 'UserMessagingPlatform#showPrivacyOptionsForm';
  const consent = 'UserMessagingPlatform#loadAndShowConsentFormIfRequired';
  late _Consent stub;
  late List<String> calls;

  setUp(() {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    SharedPreferences.setMockInitialValues({});
    calls = [];
    stub = _Consent();
    ConsentInformation.instance = stub;
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call.method);
      return null;
    });
  });

  tearDown(() {
    messenger.setMockMethodCallHandler(channel, null);
    ConsentInformation.instance = original;
    debugDefaultTargetPlatformOverride = null;
  });

  test(
      'Startup updates status without showing a consent form or requesting ads',
      () async {
    await QuranRewardedAdService.preparePrivacyOptions();
    expect(stub.updates, 1);
    expect(stub.permissionChecks, 0);
    expect(calls, isEmpty);
  });

  test('A closed route or changed account prevents any ad request', () async {
    expect(await QuranRewardedAdService.showReward(stillEligible: () => false),
        QuranTestAdResult.unavailable);
    expect(stub.updates, 0);
    expect(calls, isEmpty);
  });

  test('Disabled ads stay disabled when Google privacy options are opened',
      () async {
    await QuranRewardedAdService.setTestAdsAllowed(false);
    await QuranRewardedAdService.preparePrivacyOptions();
    expect(stub.updates, 0);
    expect(await QuranRewardedAdService.privacyOptionsStatus(),
        PrivacyOptionsRequirementStatus.required);
    expect(await QuranRewardedAdService.showPrivacyOptionsForm(), isTrue);
    expect(await QuranRewardedAdService.showReward(stillEligible: () => true),
        QuranTestAdResult.disabled);
    expect(calls, [options]);
    expect(stub.permissionChecks, 0);
  });

  test('Concurrent status checks share the update and never show a form',
      () async {
    stub.status = PrivacyOptionsRequirementStatus.notRequired;
    final results = await Future.wait([
      QuranRewardedAdService.privacyOptionsStatus(),
      QuranRewardedAdService.privacyOptionsStatus()
    ]);
    expect(results, everyElement(PrivacyOptionsRequirementStatus.notRequired));
    expect(stub.updates, 1);
    expect(calls, isEmpty);
  });

  test('An open form excludes other forms and rewarded ads', () async {
    final close = Completer<void>();
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call.method);
      await close.future;
      return null;
    });
    final shown = QuranRewardedAdService.showPrivacyOptionsForm();
    expect(await QuranRewardedAdService.showPrivacyOptionsForm(), isFalse);
    expect(await QuranRewardedAdService.showReward(stillEligible: () => true),
        QuranTestAdResult.unavailable);
    close.complete();
    expect(await shown, isTrue);
    expect(calls, [options]);
  });

  test('Form failure releases the guard and a declined request stays blocked',
      () async {
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call.method);
      if (call.method == options) throw PlatformException(code: '1');
      return null;
    });
    expect(await QuranRewardedAdService.showPrivacyOptionsForm(), isFalse);
    expect(await QuranRewardedAdService.showReward(stillEligible: () => true),
        QuranTestAdResult.unavailable);
    expect(calls, [options, consent]);
    expect(stub.permissionChecks, 1);
  });

  test('Consent update error prevents the ad form and ad request', () async {
    stub.updateFails = true;
    expect(await QuranRewardedAdService.showReward(stillEligible: () => true),
        QuranTestAdResult.unavailable);
    expect(stub.permissionChecks, 0);
    expect(calls, isEmpty);
  });
}
