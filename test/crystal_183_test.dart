import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:flutter/services.dart';
import 'package:ilahi_tefekkur/core/services/notification_service.dart';
import 'package:ilahi_tefekkur/core/services/verse_rotation.dart';
import 'package:ilahi_tefekkur/features/esma/esmaul_husna_sheet.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hijri/hijri_calendar.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:ilahi_tefekkur/core/services/scripture_library.dart';
import 'package:ilahi_tefekkur/core/services/global_sacred_search_service.dart';
import 'package:ilahi_tefekkur/core/theme/story_share_sheet.dart';
import 'package:ilahi_tefekkur/features/qibla_and_extras/devotional_tools.dart';
import 'package:ilahi_tefekkur/features/qibla_and_extras/mosque_finder.dart';
import 'package:ilahi_tefekkur/features/sacred_texts/mushaf_reader.dart';
import 'package:ilahi_tefekkur/features/sacred_texts/bible_reader.dart';
import 'package:ilahi_tefekkur/l10n/language.dart';

Widget app(Widget child, String code, {double scale = 1}) => ProviderScope(
    child: MaterialApp(
        theme: ThemeData.dark(),
        locale: Locale(code),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        builder: (c, w) => MediaQuery(
            data:
                MediaQuery.of(c).copyWith(textScaler: TextScaler.linear(scale)),
            child: w!),
        home: Scaffold(body: SafeArea(child: child))));

void small(WidgetTester t) {
  t.view.physicalSize = const Size(320, 568);
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.resetPhysicalSize);
  addTearDown(t.view.resetDevicePixelRatio);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    await ScriptureLibrary.quran();
  });
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test(
      'Widget keeps pinned Quran reference across languages and returns to the shuffled order',
      () async {
    const channel = MethodChannel('com.ilahi.tefekkur/native_bridge');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    late Map payload;
    messenger.setMockMethodCallHandler(channel, (call) async {
      payload = call.arguments as Map;
      return true;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    final language = LanguageNotifier();
    addTearDown(language.dispose);
    final prefs = await SharedPreferences.getInstance();
    final order = VerseRotation.restore(prefs).order;
    final service = NotificationAndWidgetService.instance;
    await language.select('tr');
    expect(await service.pinCustomVerseToWidget('2:282'), isTrue);
    final verse = (await ScriptureLibrary.quran())
        .firstWhere((v) => v.surah == 2 && v.number == 282);
    for (final lang in ['tr', 'en', 'ar']) {
      await language.select(lang);
      expect(
          await service.syncHourlyVerseToWidget(manualOffset: 0, order: order),
          isTrue);
      expect(payload['source'], 'pinned');
      expect(payload['language'], lang);
      expect(payload['translation'], verse.meaning(lang));
      expect(payload['arabic'], verse.text);
      expect(payload['order'], order);
    }
    await service.syncHourlyVerseToWidget(
        manualOffset: 1, order: order, forceAuto: true);
    expect(payload['source'], 'auto');
  });

  test('Hijri conversion and countdown across year end', () {
    final strings = lookupAppLocalizations(const Locale('tr'));
    for (final date in [
      DateTime(2026, 12, 31),
      DateTime(2027, 1, 1),
      DateTime(2028, 2, 29)
    ]) {
      final h = HijriCalendar.fromDate(date);
      expect(h.hijriToGregorian(h.hYear, h.hMonth, h.hDay), date);
      final next = holyDays(date, strings);
      expect(next, hasLength(8));
      expect(next.first.remaining, greaterThanOrEqualTo(0));
      expect(next.last.remaining, lessThan(356));
      expect(next.singleWhere((d) => d.name == strings.raghaib).date.weekday,
          DateTime.thursday);
    }
  });
  test('GPS results are nearby, deduplicated, localized and sorted', () {
    final items = Mosque.closest([
      {'lat': 41.02, 'lon': 29, 'name': 'B'},
      {
        'center': {'lat': 41.001, 'lon': 29},
        'tags': {'name:ar': 'جامع'}
      },
      {'lat': 41.001, 'lon': 29, 'name': 'جامع'},
      {'lat': 41.1, 'lon': 29},
      {},
      {'lat': double.nan, 'lon': 0}
    ], 41, 29, 'ar', 'مسجد');
    expect(items.map((e) => e.name), ['جامع', 'B']);
    expect(items.first.distance, closeTo(111, 1));
  });
  for (final code in ['tr', 'en', 'ar']) {
    final local = lookupAppLocalizations(Locale(code));
    group(code, () {
      late LanguageNotifier language;
      setUp(() async {
        language = LanguageNotifier();
        await language.select(code);
        await ScriptureLibrary.bible(code);
        SharedPreferences.setMockInitialValues({'huzur_locale': code});
      });
      tearDown(() => language.dispose());

      testWidgets('Mushaf opens on the requested verse, turns and saves',
          (t) async {
        small(t);
        await t
            .pumpWidget(app(const MushafReader(surah: 1), code, scale: 1.45));
        await t.runAsync(() => Future<void>.delayed(Duration.zero));
        await t.pumpAndSettle();
        final pages = find.byType(PageView);
        expect(find.textContaining(local.pageN(1)), findsWidgets);
        await t.flingFrom(t.getCenter(pages), const Offset(263, 0), 900);
        await t.pumpAndSettle();
        expect(
            (await SharedPreferences.getInstance()).getInt('mushaf.lastPage'),
            2);
        await t.tap(find.byTooltip(local.readerSettings));
        await t.pumpAndSettle();
        for (final label in [
          local.translationOn,
          local.turnRtl,
          local.deepGreen
        ]) {
          final target = find.text(label);
          await t.ensureVisible(target);
          await t.pumpAndSettle();
          await t.tap(target);
          await t.pumpAndSettle();
        }
        Navigator.of(t.element(find.text(local.readerSettings))).pop();
        await t.pumpAndSettle();
        await t.flingFrom(t.getCenter(pages), const Offset(-257, 0), 900);
        await t.pumpAndSettle();
        final prefs = await SharedPreferences.getInstance();
        expect(prefs.getInt('mushaf.lastPage'), 3);
        expect(prefs.getBool('mushaf.translation'), isTrue);
        expect(prefs.getBool('mushaf.rtl'), isFalse);
        expect(t.takeException(), isNull);
      });

      testWidgets('Bible navigation, bookmark and scoped search', (t) async {
        small(t);
        await t.pumpWidget(app(
            const BibleReader(testament: 'gospel', query: ''), code,
            scale: 1.5));
        await t.runAsync(() => Future<void>.delayed(Duration.zero));
        await t.pumpAndSettle();
        final mark = find.byTooltip(local.savePlace).first;
        await t.ensureVisible(mark);
        await t.tap(mark);
        await t.pumpAndSettle();
        expect(
            (await SharedPreferences.getInstance())
                .getStringList('library.bookmark.gospel'),
            ['40', '1', '1']);
        await t.ensureVisible(find.byTooltip(local.nextChapter));
        await t.pumpAndSettle();
        await t.tap(find.byTooltip(local.nextChapter));
        await t.runAsync(() => Future<void>.delayed(Duration.zero));
        await t.pumpAndSettle();
        expect(find.textContaining('2:1'), findsWidgets);
        expect(find.textContaining('1:1'), findsWidgets);
        await t.ensureVisible(find.textContaining('1:1').first);
        await t.pumpAndSettle();
        await t.tap(find.textContaining('1:1').first);
        await t.runAsync(() => Future<void>.delayed(Duration.zero));
        await t.pumpAndSettle();
        expect(find.byIcon(Icons.bookmark), findsWidgets);
        expect(t.takeException(), isNull);
      });

      test('Offline search finds an unread book in the active edition',
          () async {
        final search = GlobalSacredSearchService();
        final results = await search.search(
            switch (code) {
              'tr' => 'Başlangıçta Tanrı',
              'en' => 'In the beginning, God',
              _ => 'في البدء خلق'
            },
            includeBible: true);
        expect(results.any((r) => r.bibleVerse?.uniqueKey == 'bible_1_1_1'),
            isTrue);
      });

      testWidgets('Studio, calendar and tools fit a small screen', (t) async {
        small(t);
        for (final sheet in [
          const HijriTools(),
          const WorshipGuide(),
          const MosqueFinder(),
          DevotionalTools(onDhikr: () {})
        ]) {
          await t.pumpWidget(
              app(SingleChildScrollView(child: sheet), code, scale: 1.65));
          await t.pump();
          await t.pump(const Duration(milliseconds: 350));
          expect(t.takeException(), isNull);
        }
        await t.pumpWidget(app(const EsmaulHusnaSheet(), code, scale: 1.5));
        await t.pumpAndSettle();
        expect(t.takeException(), isNull);
        await t.pumpWidget(app(
            const StoryShareSheet(
                arabic: 'الحمد لله',
                turkishText: 'Text',
                reference: '1:2',
                category: 'quran'),
            code,
            scale: 1.6));
        await t.pumpAndSettle();
        await t.tap(find.text(local.postFormat));
        await t.pumpAndSettle();
        expect(t.getSize(find.byType(StudioPrint)), const Size(360, 450));
        await t.pumpWidget(const SizedBox());
      });
    });
  }
  testWidgets(
      'All five designs export exact PNG dimensions at 3x even with long text',
      (t) async {
    for (final theme in StudioTheme.values) {
      for (final story in [true, false]) {
        final key = GlobalKey();
        await t.pumpWidget(app(
            FittedBox(
                child: RepaintBoundary(
                    key: key,
                    child: StudioPrint(
                        theme: theme,
                        story: story,
                        arabic: 'بِسْمِ اللَّهِ ' * 44,
                        translation: 'Meaning ' * 110,
                        reference: '2:282',
                        category: 'quran'))),
            'ar'));
        await t.pumpAndSettle();
        expect(t.takeException(), isNull);
        expect(
            find.byType(SvgPicture).evaluate().length, greaterThanOrEqualTo(6));
        final size = await t.runAsync(() async {
          final image = await (key.currentContext!.findRenderObject()!
                  as RenderRepaintBoundary)
              .toImage(pixelRatio: 3.0);
          final data = await image.toByteData(format: ui.ImageByteFormat.png);
          image.dispose();
          return (data!.getUint32(16), data.getUint32(20));
        });
        expect(size, (1080, story ? 1920 : 1350));
      }
    }
  });
}
