import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ilahi_tefekkur/core/services/pricing_and_premium_service.dart';
import 'package:ilahi_tefekkur/core/theme/special_badge.dart';
import 'package:ilahi_tefekkur/features/paywall/liquid_glass_paywall.dart';
import 'package:ilahi_tefekkur/features/world/prayer_identity.dart';
import 'package:ilahi_tefekkur/l10n/language.dart';

const _account = PremiumState(
  accountUid: 'example',
  isPremium: true,
  activePlanId: PremiumState.developerAccess,
  regionalOffer: RegionalOffer(
      localeCode: 'tr',
      regionLabel: 'TR',
      currencySymbol: '₺',
      monthlyPrice: '',
      annualPrice: '',
      lifetimePrice: ''),
);

class _Access extends StateNotifier<PremiumState>
    implements PremiumServiceNotifier {
  _Access() : super(_account);
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

Widget _host(Widget body,
        {bool reduce = false, bool active = true, String language = 'tr'}) =>
    MaterialApp(
        locale: Locale(language),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        home: Scaffold(
            body: MediaQuery(
                data: MediaQueryData(disableAnimations: reduce),
                child: TickerMode(enabled: active, child: body))));

void main() {
  test('only a matching short-lived private grant enables developer benefits',
      () {
    const role = {'purpose': 'ios-developer-v1', 'ttl': 120, 'ad_free': true};
    const response = <String, dynamic>{
      'uid': 'example',
      'environment': 'Production',
      'entitlements': [],
      'developer_access': role
    };
    const valid = PremiumServiceNotifier.developerAccessFor;
    expect(valid(response, 'example'), isTrue);
    expect(valid({...response, 'environment': 'Sandbox'}, 'example'), isTrue);
    expect(valid(response, 'other'), isFalse);
    expect(
        valid({'uid': 'example', 'is_developer': true, 'is_premium': true},
            'example'),
        isFalse);
    for (final changed in <Map<String, dynamic>>[
      {'environment': null},
      {'entitlements': null},
      {'developer_access': true},
      {
        'developer_access': {...role, 'ttl': 0}
      },
      {
        'developer_access': {...role, 'ttl': 121}
      },
      {
        'developer_access': {...role, 'ad_free': 'true'}
      },
      {
        'developer_access': {...role, 'purpose': 'share-v1'}
      },
    ]) {
      expect(valid({...response, ...changed}, 'example'), isFalse);
    }
    expect(_account.isDeveloper, isTrue);
    expect(_account.copyWith(accountUid: 'other').isDeveloper, isFalse);
    expect(_account.copyWith(clearAccount: true).isPremium, isFalse);
    expect(_account.hasLastVerifiedPremium, isFalse);
    expect(
        _account
            .copyWith(activePlanId: PremiumServiceNotifier.kLifetimeId)
            .isDeveloper,
        isFalse);
  });
  for (final where in ['profile', 'comment', 'post']) {
    testWidgets('gold sweep, idle, reduced motion and disposal on $where',
        (t) async {
      final item = where == 'profile'
          ? const DeveloperProfileBadge()
          : PrayerAuthor(
              post: const {'author_username': 'example', 'is_developer': true},
              mask: null,
              comment: where == 'comment');
      final sweep = find.descendant(
          of: find.byType(DeveloperBadge), matching: find.byType(ShaderMask));
      await t.pumpWidget(_host(item));
      expect(sweep, findsNothing);
      await t.pump(const Duration(milliseconds: 850));
      await t.pump(const Duration(milliseconds: 550));
      expect(sweep, findsOneWidget);
      await t.pump(const Duration(milliseconds: 600));
      expect(sweep, findsNothing);
      await t.pump(const Duration(milliseconds: 3280));
      await t.pump(const Duration(milliseconds: 500));
      expect(sweep, findsOneWidget);
      await t.pumpWidget(_host(item, reduce: true));
      await t.pump(const Duration(seconds: 7));
      expect(sweep, findsNothing);
      expect(find.byType(DeveloperBadge), findsOneWidget);
      await t.pumpWidget(_host(item, active: false));
      await t.pump(const Duration(seconds: 1));
      expect(sweep, findsNothing);
      await t.pumpWidget(_host(item));
      await t.pump(const Duration(milliseconds: 880));
      await t.pump(const Duration(milliseconds: 210));
      expect(sweep, findsOneWidget);
      await t.pumpWidget(const SizedBox.shrink());
      await t.pump(const Duration(seconds: 5));
      expect(t.takeException(), isNull);
    });
  }
  for (final lang in ['tr', 'en', 'ar']) {
    testWidgets(
        'profile gold info and no purchase call to action for developer $lang',
        (t) async {
      final labels = lookupAppLocalizations(Locale(lang));
      await t.pumpWidget(_host(const DeveloperProfileBadge(), language: lang));
      await t.tap(find.byType(DeveloperBadge));
      await t.pumpAndSettle();
      expect(find.text(labels.developerBadgeMessage), findsOneWidget);
      expect(find.text(labels.iosBadgeJoin), findsNothing);
      await t.pumpWidget(ProviderScope(
          overrides: [premiumServiceProvider.overrideWith((_) => _Access())],
          child: _host(const LiquidGlassPaywallSheet(), language: lang)));
      await t.pumpAndSettle();
      expect(find.text(labels.developerBenefits), findsOneWidget);
      expect(find.text(labels.chooseYourPlan), findsNothing);
      expect(find.text(labels.verifiedDevice), findsNothing);
      expect(find.text(labels.restorePurchases), findsOneWidget);
    });
  }
}
