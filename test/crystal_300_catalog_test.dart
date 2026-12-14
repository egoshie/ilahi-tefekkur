import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ilahi_tefekkur/core/services/pricing_and_premium_service.dart';
import 'package:ilahi_tefekkur/features/paywall/liquid_glass_paywall.dart';
import 'package:ilahi_tefekkur/l10n/language.dart';

const monthly = PremiumServiceNotifier.kMonthlyId;
const annual = PremiumServiceNotifier.kAnnualId;
const lifetime = PremiumServiceNotifier.kLifetimeId;
const prices = {monthly: '₺51,99', annual: '₺481,00', lifetime: '₺1.235,90'};

Map<String, Object> response(
        {Map<String, String> items = prices,
        bool canPay = true,
        String storefront = 'TUR'}) =>
    {
      'storefront': storefront,
      'canMakePayments': canPay,
      'products': [
        for (final entry in items.entries)
          {
            'id': entry.key,
            'displayName': 'Store ${entry.key}',
            'description': 'Details',
            'displayPrice': entry.value,
            'currencyCode': 'TRY',
            'currencySymbol': '₺',
            'locale': 'tr_TR'
          }
      ]
    };

PremiumState get verified => PremiumState(
    accountUid: 'owner',
    isPremium: true,
    activePlanId: lifetime,
    regionalOffer: StoreKitCatalog.empty.offer);

class _CatalogSession extends StateNotifier<PremiumState>
    implements PremiumServiceNotifier {
  _CatalogSession()
      : super(verified.withCatalog(
            StoreKitCatalog.decode(response(items: {}, storefront: 'USA'))));
  int attempts = 0;
  @override
  Future<void> reloadCatalog() async {
    attempts++;
    state = state.withCatalog(StoreKitCatalog.decode(response()));
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  test(
      'Apple formatted prices and currency survive payment restrictions and RTL',
      () {
    const rtl = '\u200f١٢٫٥٠\u00a0ر.س.\u200f';
    final data = response(canPay: false, items: {...prices, annual: rtl});
    final row = (data['products'] as List)[1] as Map;
    row['currencyCode'] = 'SAR';
    final result = StoreKitCatalog.decode(data);
    expect(result.offer.annualPrice, rtl);
    expect(result.products[annual]?.currencyCode, 'SAR');
    expect(result.products[annual]?.displayName, 'Store $annual');
    expect(verified.withCatalog(result).storeAvailable, isFalse);
    expect(verified.withCatalog(result).isPremium, isTrue);
  });
  test('Invalid entries cannot supply a price for a missing product', () {
    final catalog = StoreKitCatalog.decode({
      'products': [
        null,
        {'id': 'unknown', 'displayPrice': 'other'},
        {'id': lifetime, 'displayPrice': '  '},
        {'id': annual, 'displayPrice': 1},
        {'id': monthly, 'displayPrice': 'a'},
        {'id': monthly, 'displayPrice': 'b'}
      ]
    });
    expect(catalog.products, isEmpty);
    expect(catalog.offer.monthlyPrice, isNull);
    expect(catalog.offer.annualPrice, isNull);
    expect(catalog.offer.lifetimePrice, isNull);
  });
  test('A cold StoreKit failure retries once without mixing storefronts',
      () async {
    var calls = 0;
    final result = await StoreKitCatalog.load(() async {
      if (++calls == 1) {
        return response(items: {monthly: 'USD sample'}, storefront: 'USA');
      }
      return response(items: {annual: 'TRY sample'});
    }, alive: () => true, delay: Duration.zero);
    expect(calls, 2);
    expect(result.offer.monthlyPrice, isNull);
    expect(result.offer.annualPrice, 'TRY sample');
    expect(result.storefront, 'TUR');
    expect(result.complete, isFalse);
  });
  test('An interrupted first call recovers with a complete catalog', () async {
    var calls = 0;
    final result = await StoreKitCatalog.load(() async {
      if (++calls == 1) throw const FormatException();
      return response();
    }, alive: () => true, delay: Duration.zero);
    expect(calls, 2);
    expect(result.complete, isTrue);
    expect(result.offer.lifetimePrice, prices[lifetime]);
  });
  test(
      'Bounded timeouts do not alter verified lifetime access or grant free access',
      () async {
    var calls = 0;
    final missing = Completer<Object?>();
    final catalog = await StoreKitCatalog.load(() {
      calls++;
      return missing.future;
    },
        alive: () => true,
        delay: Duration.zero,
        timeout: const Duration(milliseconds: 10));
    final prior = verified.copyWith(catalogLoading: true);
    final state = prior.withCatalog(catalog);
    expect(calls, 2);
    expect(state.catalogLoading, isFalse);
    expect(state.isPremium, isTrue);
    expect(state.accountUid, 'owner');
    expect(state.activePlanId, lifetime);
    expect(state.storeAvailable, isFalse);
    missing.complete(response());
    expect(state.storeProducts, isEmpty);
    final free = prior
        .copyWith(clearAccount: true)
        .withCatalog(StoreKitCatalog.decode(response()));
    expect(free.isPremium, isFalse);
    expect(free.accountUid, isNull);
  });
  test('A disposed store does not retry the catalog', () async {
    var live = true;
    var calls = 0;
    await StoreKitCatalog.load(() async {
      live = false;
      calls++;
      return response(items: {});
    }, alive: () => live, delay: Duration.zero);
    expect(calls, 1);
  });
  for (final lang in ['tr', 'en', 'ar']) {
    testWidgets(
        '$lang lifetime owners see storefront and can retry all three prices',
        (t) async {
      final store = _CatalogSession();
      final strings = lookupAppLocalizations(Locale(lang));
      await t.pumpWidget(ProviderScope(
          overrides: [premiumServiceProvider.overrideWith((ref) => store)],
          child: MaterialApp(
              locale: Locale(lang),
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              home: const Scaffold(body: LiquidGlassPaywallSheet()))));
      await t.pumpAndSettle();
      final scrollable = find.byType(Scrollable).first;
      final retry = find.byKey(const ValueKey('retry-store-prices'));
      final region = find.text(strings.catalogRegionUnavailable('USA'));
      await t.scrollUntilVisible(region, 100, scrollable: scrollable);
      await t.pumpAndSettle();
      expect(
          find.text(strings.catalogRegionUnavailable('USA')), findsOneWidget);
      await t.ensureVisible(retry);
      await t.pumpAndSettle();
      await t.tap(retry);
      await t.pumpAndSettle();
      expect(store.attempts, 1);
      expect(retry, findsNothing);
      for (final entry in prices.entries) {
        final value = entry.value;
        await t.scrollUntilVisible(find.text(value), 100,
            scrollable: scrollable);
        await t.pumpAndSettle();
        expect(find.text(value), findsOneWidget);
        expect(find.text('Store ${entry.key}'), findsOneWidget);
        expect(find.text('Details'), findsWidgets);
      }
      expect(t.takeException(), isNull);
    });
  }
}
