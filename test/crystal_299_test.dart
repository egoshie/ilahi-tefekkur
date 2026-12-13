import 'dart:async';
import 'package:ilahi_tefekkur/features/world/world_country_panel.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ilahi_tefekkur/core/services/huzur_api_service.dart';
import 'package:ilahi_tefekkur/core/services/prayer_service.dart';
import 'package:ilahi_tefekkur/core/services/pricing_and_premium_service.dart';
import 'package:ilahi_tefekkur/core/theme/glass_container.dart';
import 'package:ilahi_tefekkur/features/ai_huzur/chat_memory.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));
  final now = DateTime.utc(2026, 12, 13);
  final monthly = <Object?, Object?>{
    'productId': PremiumServiceNotifier.kMonthlyId,
    'purchasedAt': now.subtract(const Duration(days: 1)).millisecondsSinceEpoch,
    'expiresAt': now.add(const Duration(days: 29)).millisecondsSinceEpoch,
    'originalId': '781'
  };
  final annual = <Object?, Object?>{
    'productId': PremiumServiceNotifier.kAnnualId,
    'purchasedAt': now.subtract(const Duration(days: 9)).millisecondsSinceEpoch,
    'expiresAt': now.add(const Duration(days: 356)).millisecondsSinceEpoch,
  };
  test('Scheduled change, refund and upgrade never activate a future plan', () {
    const active = PremiumServiceNotifier.activeRow;
    for (final invalid in [
      {'purchasedAt': now.add(const Duration(days: 29)).millisecondsSinceEpoch},
      {'purchasedAt': 'bad'},
      {'isUpgraded': true},
      {'revoked': true},
      {'revocationDate': 1},
      {'verified': false},
      {'expiresAt': null}
    ]) {
      expect(
          active([
            {...annual, ...invalid}
          ], now),
          isNull);
      expect(
          active([
            monthly,
            {...annual, ...invalid}
          ], now),
          same(monthly));
    }
    expect(active([annual, monthly], now), same(monthly));
    expect(active([monthly, annual], now), same(monthly));
    expect(
        active([
          annual,
          monthly,
          {'productId': PremiumServiceNotifier.kLifetimeId}
        ], now)?['productId'],
        PremiumServiceNotifier.kLifetimeId);
  });
  test('Grace access ends at the verified deadline, not the refresh timer', () {
    final end = now.add(const Duration(seconds: 8));
    final row = {
      ...monthly,
      'expiresAt': now.millisecondsSinceEpoch,
      'gracePeriod': true,
      'graceExpiresAt': end.millisecondsSinceEpoch
    };
    const check = PremiumServiceNotifier.storeKitEntitlement;
    expect(check(row, now)?.until.toUtc(), end);
    expect(check(row, end), isNull);
    expect(check({...row, 'gracePeriod': false}, now), isNull);
  });
  test(
      'Community posts reject a mismatched, preview, expired or unverified account',
      () {
    final verified = {
      'verified': true,
      'is_premium': true,
      'uid': 'owner',
      'product_id': monthly['productId'],
      'expires_at_ms': monthly['expiresAt'],
      'original_transaction_id': 781
    };
    bool allowed(Map<String, dynamic> extra) =>
        HuzurApiService.matchesCommunityEntitlement(
            monthly, {...verified, ...extra}, 'owner', now);
    expect(allowed({}), isTrue);
    for (final patch in [
      {'preview_only': true},
      {'revoked': true},
      {'uid': 'another'},
      {'is_premium': false},
      {'product_id': annual['productId']},
      {'original_transaction_id': 123},
      {'verified': false},
      {'expires_at_ms': now.millisecondsSinceEpoch}
    ]) {
      expect(allowed(patch), isFalse, reason: patch.keys.first);
    }
  });
  test(
      'Legacy compatibility only for a tokenless, verified, identical existing owner',
      () {
    final apple = {...monthly, 'hasAppAccountToken': false};
    final record = <String, dynamic>{
      'verified': true,
      'is_premium': true,
      'uid': 'owner',
      'original_transaction_id': '781',
      'product_id': monthly['productId'],
      'expires_at_ms': monthly['expiresAt']
    };
    const missing = HuzurApiException('legacy',
        statusCode: 409, apiCode: 'legacy_claim_required');
    const retry = HuzurApiService.isMissingTokenError;
    const bound = HuzurApiService.hasExistingOwner;
    expect(retry(apple, missing), isTrue);
    expect(retry(monthly, missing), isFalse);
    expect(retry({...apple, 'hasAppAccountToken': true}, missing), isFalse);
    for (final error in [
      const HuzurApiException('forbidden', statusCode: 403),
      const HuzurApiException('wrong',
          statusCode: 409, apiCode: 'purchase_already_bound'),
      const HuzurApiException('outage',
          statusCode: 503, apiCode: 'legacy_claim_required')
    ]) {
      expect(retry(apple, error), isFalse);
    }
    expect(bound(apple, record, 'owner', now), isTrue);
    expect(bound(monthly, record, 'owner', now), isFalse);
    expect(bound(apple, record, 'other', now), isFalse);
    for (final patch in [
      {'uid': null},
      {'firebase_uid': 'other'},
      {'original_transaction_id': null},
      {'original_transaction_id': '782'},
      {'revoked': true},
      {'verified': false},
      {'preview_only': true},
      {'is_premium': false},
      {'product_id': annual['productId']},
      {'expires_at_ms': now.millisecondsSinceEpoch}
    ]) {
      expect(bound(apple, {...record, ...patch}, 'owner', now), isFalse,
          reason: patch.keys.first);
    }
  });
  test('Late ad completion after account deletion cannot recreate a reward',
      () async {
    final ad = Completer<bool>();
    final started = Completer<void>();
    final pending = AccountQuestionRewards.reserve('a', () {
      started.complete();
      return ad.future;
    });
    await started.future;
    await AccountQuestionRewards.clearForAccount('a');
    ad.complete(true);
    expect(await pending, isFalse);
    expect(await AccountQuestionRewards.earned('a'), isFalse);
  });
  test('One reservation admits only one simultaneous completion', () async {
    expect(await AccountQuestionRewards.reserve('b', () async => true), isTrue);
    final one = AccountQuestionRewards.complete('b');
    await expectLater(AccountQuestionRewards.complete('b'), throwsStateError);
    await one;
    expect(await AccountQuestionRewards.earned('b'), isFalse);
  });
  test('Calendar cache follows changes in city and calculation method',
      () async {
    final engine = PrayerEngineNotifier();
    addTearDown(engine.dispose);
    final previous = engine.state;
    await engine.setCity(kGlobalCityPresets.last);
    expect(engine.state.selectedCity, same(kGlobalCityPresets.last));
    expect(engine.state.qiblaDirection, isNot(previous.qiblaDirection));
    engine.setMethod(CalculationMethodChoice.egyptian);
    expect(engine.state.methodChoice, CalculationMethodChoice.egyptian);
    expect(engine.state.timeUntilNext.isNegative, isFalse);
    expect(engine.upcomingPrayerNotificationTimes(days: 2), isNotEmpty);
  });
  test(
      'World dropdown deduplicates country codes and fails safely on bad ranking data',
      () {
    final rows = WorldCountryPanel.countries([
      {'country_code': 'tr', 'country_name': 'Türkiye'},
      {'country_code': ' TR '},
    ]);
    expect(rows.single['country_code'], 'TR');
    expect(rows.single['country_name'], 'Türkiye');
    expect(WorldCountryPanel.countries([], ranked: true), isEmpty);
    expect(
        WorldCountryPanel.countries([
          {'country_code': 'TR', 'total_count': '10'}
        ], ranked: true)
            .single['total_count'],
        10);
    for (final invalid in [null, -1, 'bad', {}, []]) {
      expect(
          () => WorldCountryPanel.countries([
                {'country_code': 'TR', 'total_count': invalid}
              ], ranked: true),
          throwsFormatException);
    }
  });
  for (final dark in [true, false]) {
    testWidgets('Hidden surfaces skip blur in dark=$dark mode', (w) async {
      await w.pumpWidget(MaterialApp(
          theme: dark ? ThemeData.dark() : ThemeData.light(),
          home: const TickerMode(
              enabled: false,
              child: GlassContainer(enableBlur: true, child: Text('Huzur')))));
      expect(find.byType(BackdropFilter), findsNothing);
      expect(w.takeException(), isNull);
    });
  }
}
