import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ilahi_tefekkur/core/services/pricing_and_premium_service.dart';
import 'package:ilahi_tefekkur/features/paywall/legal_document.dart';
import 'package:ilahi_tefekkur/features/paywall/liquid_glass_paywall.dart';
import 'package:ilahi_tefekkur/features/profile/profile_screen.dart';
import 'package:ilahi_tefekkur/l10n/language.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Apple implements UserInfo {
  @override
  String get providerId => 'apple.com';
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Account implements User {
  @override
  bool get isAnonymous => false;
  @override
  String get uid => 'apple-test';
  @override
  List<UserInfo> get providerData => [_Apple()];
  @override
  String get displayName => 'Huzur';
  @override
  String get email => 'example@example.org';
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Store extends StateNotifier<PremiumState>
    implements PremiumServiceNotifier {
  _Store()
      : super(const PremiumState(
          activePlanId: 'free',
          accountUid: 'apple-test',
          storeAvailable: true,
          regionalOffer: RegionalOffer(
              localeCode: 'tr',
              regionLabel: 'TR',
              currencySymbol: '₺',
              monthlyPrice: '₺49,99',
              annualPrice: '₺499,99',
              lifetimePrice: '₺999,99'),
        ));
  int restores = 0;
  @override
  Future<void> restorePurchases() async {
    restores++;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

Widget _app(String code, Widget page, {_Store? store}) => ProviderScope(
        overrides: [
          if (store != null) premiumServiceProvider.overrideWith((_) => store),
        ],
        child: MaterialApp(
          locale: Locale(code),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: page,
        ));

Future<void> _reveal(WidgetTester tester, String label) async {
  final scroll = tester.state<ScrollableState>(find.byType(Scrollable).first);
  final target = find.text(label);
  for (var i = 0; i < 40 && target.evaluate().isEmpty; i++) {
    scroll.position.jumpTo(scroll.position.pixels + 110);
    await tester.pump();
  }
  expect(target, findsOneWidget, reason: label);
  await Scrollable.ensureVisible(tester.element(target), alignment: 0.5);
  await tester.pumpAndSettle();
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));
  for (final lang in ['tr', 'en', 'ar']) {
    final text = lookupAppLocalizations(Locale(lang));
    testWidgets('$lang signed-in profile offers cancellable deletion',
        (t) async {
      await t.pumpWidget(
          _app(lang, ProfileScreen(session: Stream.value(_Account()))));
      await t.pumpAndSettle();
      await _reveal(t, text.deleteMyAccount);
      await t.tap(find.text(text.deleteMyAccount));
      await t.pumpAndSettle();
      expect(find.text(text.thisPermanentlyDeletesYourHuzurAccount),
          findsOneWidget);
      expect(find.text(text.deleteAccount), findsOneWidget);
      await t.tap(find.text(text.cancel));
      await t.pumpAndSettle();
      expect(find.byType(AlertDialog), findsNothing);
      expect(find.text(text.deleteMyAccount), findsOneWidget);
    });

    testWidgets(
        '$lang store offers local prices, renewal terms, restore and both policies',
        (t) async {
      final store = _Store();
      await t.pumpWidget(_app(
          lang, const Scaffold(body: LiquidGlassPaywallSheet()),
          store: store));
      await t.pumpAndSettle();
      for (final label in [
        '₺49,99',
        '₺499,99',
        '₺999,99',
        text.renewalNotice,
        text.restorePurchases
      ]) {
        await _reveal(t, label);
        expect(find.text(label), findsOneWidget);
      }
      await t.pumpAndSettle();
      await t.tap(find.text(text.restorePurchases));
      await t.pumpAndSettle();
      expect(store.restores, 1);
      for (final (label, body) in [
        (text.privacyPolicy, text.privacySummary),
        (text.termsOfUse, text.termsSummary)
      ]) {
        await t.ensureVisible(find.text(label));
        await t.pumpAndSettle();
        await t.tap(find.text(label));
        await t.pumpAndSettle();
        expect(find.text(body), findsOneWidget);
        expect(find.text(text.openOfficialDocumentInSafari), findsOneWidget);
        expect(find.text(text.fullLegalText), findsOneWidget);
        Navigator.of(t.element(find.text(body))).pop();
        await t.pumpAndSettle();
      }
    });
  }
  for (final privacy in [true, false]) {
    testWidgets(
        'full 201 ${privacy ? "privacy" : "license"} document renders offline',
        (t) async {
      await t.pumpWidget(_app('ar', LegalDocument(privacy: privacy)));
      await t.pumpAndSettle();
      expect(find.textContaining('1.0.0+202'), findsOneWidget);
      expect(find.byType(CircularProgressIndicator), findsNothing);
      expect(t.takeException(), isNull);
    });
  }
}
