import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ilahi_tefekkur/core/services/app_startup_service.dart';
import 'package:ilahi_tefekkur/core/services/pricing_and_premium_service.dart';
import 'package:ilahi_tefekkur/core/services/play_entitlements.dart';
import 'package:ilahi_tefekkur/core/services/huzur_api_service.dart';

class _Provider implements UserInfo {
  _Provider(this.providerId);
  @override
  final String providerId;
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _User implements User {
  _User(this.uid, String id, {this.isAnonymous = false})
      : providerData = [_Provider(id)];
  @override
  final String uid;
  @override
  final bool isAnonymous;
  @override
  final List<UserInfo> providerData;
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  test('Provider changes do not merge accounts by name or email', () {
    expect(AppStartupService.accountUid(_User('fixture-a', 'apple.com')),
        'fixture-a');
    expect(AppStartupService.accountUid(_User('fixture-b', 'google.com')),
        'fixture-b');
    expect(
        AppStartupService.accountUid(
            _User('fixture-c', 'google.com', isAnonymous: true)),
        isNull);
    expect(
        AppStartupService.accountUid(_User('fixture-d', 'password')), isNull);
    expect(AppStartupService.accountUid(null), isNull);
  });
  test('Purchase must carry a well formed account binding', () {
    for (final value in [
      null,
      '',
      'invalid',
      '00000000-0000-4000-8000-000000000000 trailing'
    ]) {
      expect(PremiumServiceNotifier.validToken(value), isFalse);
    }
    expect(
        PremiumServiceNotifier.validToken(
            '00000000-0000-4000-8000-000000000001'),
        isTrue);
  });
  test('Play cannot silently use Apple SKUs when Console products are missing',
      () {
    expect(
        PlayEntitlements.sku.values
            .where((s) => s.startsWith('com.ilahi.tefekkur.')),
        isEmpty);
    if (PlayEntitlements.sku.values.any((s) => s.isEmpty)) {
      expect(PlayEntitlements.configured, isFalse);
    }
  });
  test('No implicit transfer on Firebase account recreation or stale restore',
      () async {
    var calls = 0;
    await expectLater(
        HuzurApiService.publishWithCommunityProof(
            rows: [
              {'signedTransaction': 'test'}
            ],
            expectedUid: 'old',
            currentUid: () => 'new',
            verify: (value) async {
              calls++;
              return {};
            },
            publish: () async {
              calls++;
              return {};
            }),
        throwsA(
            isA<HuzurApiException>().having((e) => e.statusCode, 'code', 401)));
    expect(calls, 0);
  });
}
