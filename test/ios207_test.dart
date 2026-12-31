import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:html/parser.dart' as html;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:ilahi_tefekkur/core/services/huzur_api_service.dart';
import 'package:ilahi_tefekkur/features/paywall/legal_document.dart';
import 'package:ilahi_tefekkur/features/world/dua_pin_panel.dart';
import 'package:ilahi_tefekkur/features/world/dua_share_actions.dart';
import 'package:ilahi_tefekkur/features/world/prayer_identity.dart';
import 'package:ilahi_tefekkur/l10n/language.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Client extends HuzurApiService {
  _Client(http.Client client)
      : super(client: client, baseUrl: 'https://fixture.invalid');
  @override
  Future<Map<String, String>> postingHeaders(String uid) async => {};
}

void main() {
  final ios = TargetPlatformVariant.only(TargetPlatform.iOS);
  test(
      'Both confirmation schedules cover five minutes without an unbounded timer',
      () {
    for (final schedule in [sharePollSeconds, pinPollSeconds]) {
      expect(schedule.reduce((a, b) => a + b), 300);
      expect(schedule.every((n) => n >= 2 && n <= 15), isTrue);
    }
  });
  for (final l in ['tr', 'en', 'ar']) {
    final t = lookupAppLocalizations(Locale(l));
    Widget app(Widget child) => MaterialApp(
        locale: Locale(l),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        builder: (ctx, body) => MediaQuery(
            data: MediaQuery.of(ctx)
                .copyWith(textScaler: const TextScaler.linear(1.5)),
            child: body!),
        home: Scaffold(body: child));
    testWidgets(
        '207 $l direct submission requires a tap, no SDK, no credit, expiry returns to standard',
        (tester) async {
      SharedPreferences.setMockInitialValues({});
      var state = 'premium', submits = 0;
      final api = _Client(MockClient((r) async {
        if (r.url.path.endsWith('/readiness')) {
          return http.Response(
              '{"platform":"ios","purpose":"share-v1","ready":true,"phase":"live"}',
              200,
              headers: {'content-type': 'application/json'});
        }
        expect(r.headers['X-Huzur-Share-Policy'], 'ios207');
        expect(r.headers.containsKey('X-Huzur-Share-Credit'), isFalse);
        if (r.url.path.endsWith('/posts')) {
          submits++;
          state = 'available';
          return http.Response('{"detail":"credit_required"}', 409);
        }
        expect(r.url.path.endsWith('/status'), isTrue);
        return http.Response(
            jsonEncode(
                {'policy': 'ios207', 'purpose': 'share-v1', 'state': state}),
            200);
      }));
      addTearDown(api.close);
      await tester.pumpWidget(ProviderScope(
          overrides: [
            shareVideoProvider
                .overrideWithValue((_, __) async => fail('ad started'))
          ],
          child: app(DuaShareActions(
              uid: 'a',
              api: api,
              current: () => true,
              draft: () => 'My prayer',
              cancel: () {},
              sending: false,
              confirm: (credit) async {
                expect(credit, isNull);
                await expectLater(
                    api.createDuaPost(
                        body: 'My prayer',
                        countryCode: 'TR',
                        expectedUid: 'a',
                        operationId: 'id'),
                    throwsA(isA<HuzurApiException>()
                        .having((e) => e.apiCode, 'code', 'credit_required')));
              }))));
      await tester.pumpAndSettle();
      expect(find.text(t.sharePremiumDirect), findsOneWidget);
      expect(find.text(t.shareOne), findsNothing);
      expect(submits, 0);
      await tester.tap(find.text(t.postPrayer));
      await tester.pumpAndSettle();
      expect(submits, 1);
      expect(find.text(t.shareOne), findsOneWidget);
    }, variant: ios);
    testWidgets('207 $l 320pt identity, badge, and offline documents',
        (tester) async {
      tester.view.physicalSize = const Size(320, 568);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final name = 'z' * 24;
      await tester.pumpWidget(app(SingleChildScrollView(
          child: Column(children: [
        PrayerAuthor(
            post: {'author_username': name, 'is_premium': true}, mask: null),
        AuthorOptions(
            data: {'username': name, 'username_confirmation': 'a' * 64},
            mask: null,
            selected: null,
            onSelect: (_) {}),
        const MemberCard(offer: true)
      ]))));
      await tester.pumpAndSettle();
      final handles = find.text('@$name');
      expect(handles, findsNWidgets(2));
      for (final label in tester.widgetList<Text>(handles)) {
        expect(label.textDirection, TextDirection.ltr);
      }
      expect(Directionality.of(tester.element(handles.first)),
          l == 'ar' ? TextDirection.rtl : TextDirection.ltr);
      expect(tester.takeException(), isNull);
      for (final privacy in [true, false]) {
        final source = await tester.runAsync(() => rootBundle
            .loadString(privacy ? 'docs/privacy.html' : 'docs/eula.html'));
        final page = html.parse(source!);
        final article = page.querySelector('article[lang="$l"]')!;
        expect(
            article
                .querySelectorAll('[lang]')
                .where((child) => child.attributes['lang'] != l),
            isEmpty);
        if (l != 'ar') {
          expect(RegExp(r'[ء-ي]').hasMatch(article.text), isFalse);
        } else {
          expect(article.attributes['dir'], 'rtl');
          expect(article.text,
              isNot(contains('يتطلب المساعد تسجيل الدخول عبر Apple.')));
        }
        expect(article.text, isNot(contains('Google veya Apple veya')));
        await tester.pumpWidget(
            app(LegalDocument(key: ValueKey(privacy), privacy: privacy)));
        await tester.pumpAndSettle();
        expect(find.textContaining('1.0.0+208'), findsOneWidget);
        expect(tester.takeException(), isNull);
      }
      if (l == 'ar') {
        expect(t.privacySummary, isNot(contains('تسجيل الدخول عبر Apple.')));
      }
      expect(t.privacySummary, contains(t.ameenIsFreePostingRequiresHuzur));
      expect(t.termsSummary, contains(t.shareSeparate));
    });
  }
  testWidgets('A 206 API cannot ask a 207 member for an ad', (tester) async {
    final api = _Client(MockClient((r) async =>
        http.Response('{"purpose":"share-v1","state":"available"}', 200)));
    addTearDown(api.close);
    await expectLater(
        api.shareStatus('a'),
        throwsA(isA<HuzurApiException>()
            .having((e) => e.apiCode, 'policy', 'policy_unavailable')));
  }, variant: ios);
}
