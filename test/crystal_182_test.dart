import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_compass/flutter_compass.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ilahi_tefekkur/core/services/huzur_api_service.dart';
import 'package:ilahi_tefekkur/core/services/pricing_and_premium_service.dart';
import 'package:ilahi_tefekkur/features/profile/profile_screen.dart';
import 'package:ilahi_tefekkur/features/qibla_and_extras/qibla_and_tools_screen.dart';
import 'package:ilahi_tefekkur/features/world/dua_community_panel.dart';
import 'package:ilahi_tefekkur/features/world/earth_view.dart';
import 'package:ilahi_tefekkur/l10n/language.dart';
import 'package:ilahi_tefekkur/l10n/readings.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Feed extends HuzurApiService {
  _Feed(this.read);
  Future<Map<String, dynamic>> Function() read;
  int reactions = 0;
  String? posted;
  @override
  Future<Map<String, dynamic>> createDuaPost({
    required String body,
    required String countryCode,
    required String expectedUid,
    String? operationId,
  }) async {
    if (offline) throw TimeoutException('offline');
    posted = body;
    return {
      'created': true,
      'post': {'id': '5ad02d8b-e53f-4007-b749-a495a728f7ba'}
    };
  }

  @override
  Future<Map<String, dynamic>> submissionStatus(
          String owner, String operation) async =>
      {'created': false, 'idempotency': 'v1'};

  bool restricted = false;
  bool offline = false;
  @override
  Future<Map<String, dynamic>> getDuaPosts({int limit = 30}) => read();
  @override
  Future<Map<String, dynamic>> getCurrentUser() async => offline
      ? throw TimeoutException('offline')
      : {
          'community_restriction': {'active': restricted}
        };
  @override
  Future<Map<String, dynamic>> amenDuaPost(String postId) async {
    reactions++;
    return {'amin_count': 3};
  }
}

class _Access extends StateNotifier<PremiumState>
    implements PremiumServiceNotifier {
  _Access(bool premium)
      : super(PremiumState(
            isPremium: premium,
            accountUid: premium ? 'user' : null,
            activePlanId: premium ? 'annual' : '',
            regionalOffer: const RegionalOffer(
                localeCode: 'tr',
                regionLabel: 'TR',
                currencySymbol: 'TL',
                monthlyPrice: '',
                annualPrice: '',
                lifetimePrice: '')));
  @override
  Future<bool> ensureStoreKitPremiumAccess() async => state.isPremium;
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

Widget _shell(Widget child,
    {String language = 'tr',
    bool premium = false,
    Stream<CompassEvent>? compass}) {
  return ProviderScope(
      overrides: [
        premiumServiceProvider.overrideWith((ref) => _Access(premium)),
        compassStreamProvider.overrideWithValue(compass),
      ],
      child: MaterialApp(
          locale: Locale(language),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          home: Scaffold(body: child)));
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));
  test('The three ARB files contain identical keys and placeholders', () {
    Map<String, dynamic> read(String code) =>
        jsonDecode(File('lib/l10n/app_$code.arb').readAsStringSync())
            as Map<String, dynamic>;
    final base = read('tr');
    Iterable<String> params(String s) =>
        RegExp(r'\{p\d+\}').allMatches(s).map((m) => m[0]!);
    for (final code in ['ar', 'en']) {
      final copy = read(code);
      expect(copy.keys, unorderedEquals(base.keys));
      for (final key in copy.keys) {
        expect(copy[key], isNotEmpty, reason: key);
        expect(params(copy[key]), unorderedEquals(params(base[key])),
            reason: key);
      }
    }
    expect({'tr', 'en', 'ar'}.map((k) => surahCacheKey(1, k)).toSet(),
        hasLength(3));
    expect(surahNamesEn, hasLength(114));
    expect(surahNamesAr, hasLength(114));
  });

  testWidgets('Language selector stays available if Firebase is unavailable',
      (t) async {
    await t.pumpWidget(_shell(const ProfileScreen(), language: 'en'));
    await t.pump(const Duration(seconds: 13));
    await t.pump();
    expect(find.byType(LanguageSelector), findsOneWidget);
    expect(find.text('Profile unavailable.'), findsOneWidget);
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('Language selector updates the route, mirrors it and persists',
      (t) async {
    await t.pumpWidget(ProviderScope(
        child: Consumer(
            builder: (context, ref, _) => MaterialApp(
                locale: ref.watch(languageProvider),
                supportedLocales: AppLocalizations.supportedLocales,
                localizationsDelegates: AppLocalizations.localizationsDelegates,
                home: Scaffold(
                    body: Builder(
                        builder: (c) => Column(children: [
                              const LanguageSelector(),
                              Text(c.l10n.tools)
                            ])))))));
    await t.pumpAndSettle();
    expect(find.text('Araçlar'), findsOneWidget);
    for (final (label, translation, code) in [
      ('English', 'Tools', 'en'),
      ('العربية', 'أدوات', 'ar')
    ]) {
      await t.tap(find.byType(LanguageSelector));
      await t.pumpAndSettle();
      await t.tap(find.text(label).last);
      await t.pumpAndSettle();
      expect(find.text(translation), findsOneWidget);
      expect(Directionality.of(t.element(find.text(translation))),
          code == 'ar' ? TextDirection.rtl : TextDirection.ltr);
      expect(
          (await SharedPreferences.getInstance())
              .getString(LanguageNotifier.preference),
          code);
    }
    final container = ProviderContainer();
    addTearDown(container.dispose);
    container.read(languageProvider);
    await t.pump();
    expect(container.read(languageProvider), const Locale('ar'));
    await container.read(languageProvider.notifier).select('tr');
  });
  test(
      'Compass crosses north without a full turn, debounces haptics and rejects drift',
      () {
    final filter = CompassFilter();
    expect(filter.update(359, 3, 1), isTrue);
    expect(filter.update(1, 3, 1), isFalse);
    expect(filter.heading, closeTo(359.36, .01));
    filter.update(358, 35, 1);
    expect(filter.aligned, isFalse);
    expect(filter.update(1, null, 1), isFalse);
    expect(filter.update(double.nan, 3, 0), isFalse);
    expect(headingDelta(2, 358), 4);
    expect(headingDelta(358, 2), -4);
  });
  testWidgets('Missing sensor offers retry and stops on disposal', (t) async {
    final controller = StreamController<CompassEvent>.broadcast();
    await t.pumpWidget(
        _shell(const QiblaAndToolsScreen(), compass: controller.stream));
    await t.pump(const Duration(seconds: 7));
    expect(find.textContaining('Pusula kullanılamıyor'), findsOneWidget);
    await t.ensureVisible(find.text('Tekrar dene'));
    await t.tap(find.text('Tekrar dene'));
    await t.pump();
    controller.add(CompassEvent.fromList([90, 0, 45]));
    await t.pump();
    expect(find.textContaining('Kalibrasyon gerekli'), findsOneWidget);
    await t.pumpWidget(const SizedBox());
    expect(controller.hasListener, isFalse);
    await controller.close();
  });

  test('Great circle bisects the shortest path even across the date line', () {
    const a = EarthPoint(0, 179), b = EarthPoint(0, -179);
    expect(a.towards(b, .5).lon.abs(), closeTo(180, .0001));
    const city = EarthPoint(41.0082, 28.9784);
    expect(city.distanceKm, inInclusiveRange(2380, 2430));
    expect(city.towards(EarthPoint.kaaba, .5).distanceKm,
        closeTo(city.distanceKm / 2, .001));
    expect(EarthPoint.kaaba.distanceKm, 0);
  });
  testWidgets(
      'Globe accepts drags, inertial motion, zoom and both focus actions',
      (t) async {
    await t.pumpWidget(_shell(const Center(
        child: SizedBox(
            width: 330, child: EarthView(origin: EarthPoint(40, 32))))));
    await t.pump();
    await t.fling(find.byType(EarthView), const Offset(125, 20), 650);
    await t.pump(const Duration(seconds: 1));
    for (final label in ['Kâbe’ye odaklan', 'Konumuma odaklan']) {
      await t.tap(find.text(label));
      await t.pump(const Duration(seconds: 1));
    }
    await t.tap(find.byTooltip('Yakınlaştır'));
    await t.pump();
    await t.pumpWidget(const SizedBox());
  });

  testWidgets(
      'Timeout ends loading, retry shows empty data, late completion ignored',
      (t) async {
    final stalled = Completer<Map<String, dynamic>>();
    final api = _Feed(() => stalled.future);
    addTearDown(api.close);
    await t.pumpWidget(_shell(DuaCommunityPanel(api: api)));
    await t.pump();
    expect(find.byType(LinearProgressIndicator), findsOneWidget);
    await t.pump(const Duration(seconds: 19));
    await t.pump();
    expect(find.byType(LinearProgressIndicator), findsNothing);
    expect(find.text('Dualar şu anda yüklenemedi.'), findsOneWidget);
    api.read = () async => {'posts': []};
    await t.tap(find.text('Tekrar dene'));
    await t.pump();
    await t.pump();
    stalled.complete({
      'posts': [
        {'id': 'old', 'body': 'stale'}
      ]
    });
    await t.pump();
    expect(find.text('Henüz paylaşılan dua yok.'), findsOneWidget);
    expect(find.text('stale'), findsNothing);
    await t.pumpWidget(const SizedBox());
  });
  testWidgets('Malformed response and network errors remain retryable',
      (t) async {
    final api = _Feed(() async => {'posts': 'bad'});
    addTearDown(api.close);
    await t.pumpWidget(_shell(DuaCommunityPanel(api: api)));
    await t.pump();
    await t.pump();
    expect(find.text('Tekrar dene'), findsOneWidget);
    api.read = () async => throw const SocketException('offline');
    await t.tap(find.text('Tekrar dene'));
    await t.pump();
    await t.pump();
    expect(find.text('Dualar şu anda yüklenemedi.'), findsOneWidget);
    await t.pumpWidget(const SizedBox());
  });
  testWidgets(
      'Offline community preserves the local Premium composer and draft',
      (t) async {
    final api = _Feed(() async => throw TimeoutException('offline'))
      ..offline = true;
    addTearDown(api.close);
    await t.pumpWidget(
        _shell(DuaCommunityPanel(api: api, uid: 'user'), premium: true));
    await t.pumpAndSettle();
    await t.tap(find.text('Dua yaz'));
    await t.pumpAndSettle();
    const draft = 'Kabul olmasını dilerim';
    await t.enterText(find.byType(TextField), draft);
    final send = find.text('Duanı paylaş');
    await t.ensureVisible(send);
    await t.tap(send);
    await t.pumpAndSettle();
    expect(api.posted, isNull);
    expect(find.text(draft), findsOneWidget);
    api.offline = false;
    final retry = find.text(appText.submissionCheck);
    await t.ensureVisible(retry);
    await t.tap(retry);
    await t.pumpAndSettle();
    expect(api.posted, draft);
    expect(find.text('Dua yaz'), findsOneWidget);
    await t.pumpWidget(const SizedBox());
  });
  for (final role in ['guest', 'free', 'premium', 'restricted']) {
    testWidgets('Community permissions, reactions and composer for $role',
        (t) async {
      final api = _Feed(() async => {
            'posts': [
              {
                'id': 'a',
                'body': 'Test dua',
                'amin_count': 2,
                'country_code': 'TR',
                'author_public_id': 'test',
                'created_at': DateTime.now()
                    .subtract(const Duration(hours: 2))
                    .toIso8601String()
              }
            ]
          })
        ..restricted = role == 'restricted';
      addTearDown(api.close);
      await t.pumpWidget(_shell(
          DuaCommunityPanel(api: api, uid: role == 'guest' ? null : 'user'),
          premium: role == 'premium'));
      await t.pump();
      await t.pump();
      expect(find.text('Test dua'), findsOneWidget);
      expect(find.text('2 saat önce'), findsOneWidget);
      expect(find.text('Dua yaz'),
          role == 'premium' ? findsOneWidget : findsNothing);
      await t.ensureVisible(find.text('Âmin  ·  2'));
      await t.tap(find.text('Âmin  ·  2'));
      await t.pump();
      await t.pump(const Duration(milliseconds: 500));
      final allowed = role == 'free' || role == 'premium';
      expect(api.reactions, allowed ? 1 : 0);
      if (allowed) expect(find.text('Âmin  ·  3'), findsOneWidget);
      if (role == 'premium') {
        await t.ensureVisible(find.text('Dua yaz'));
        await t.tap(find.text('Dua yaz'));
        await t.pumpAndSettle();
        expect(find.byType(TextField), findsOneWidget);
        final send = find.text('Duanı paylaş');
        await t.ensureVisible(send);
        await t.tap(send);
        await t.pumpAndSettle();
        expect(find.text('En az 8 karakter yazmalısın.'), findsOneWidget);
        expect(api.posted, isNull);
        await t.enterText(find.byType(TextField), '  Test içerik  ');
        await t.pumpAndSettle();
        await t.ensureVisible(send);
        await t.tap(send);
        await t.pumpAndSettle();
        expect(api.posted, 'Test içerik');
        expect(find.byType(TextField), findsNothing);
      }
      await t.pumpWidget(const SizedBox());
    });
  }
}
