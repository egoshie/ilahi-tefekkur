import 'package:ilahi_tefekkur/l10n/language.dart';
import 'package:ilahi_tefekkur/features/paywall/liquid_glass_paywall.dart';
import 'package:ilahi_tefekkur/features/sacred_texts/quran_audio_player_sheet.dart';
import 'package:flutter/services.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ilahi_tefekkur/core/services/database_seeder.dart';
import 'package:ilahi_tefekkur/core/services/tasbih_session_service.dart';
import 'package:ilahi_tefekkur/core/models/v42_models.dart';
import 'package:ilahi_tefekkur/core/theme/liquid_glass_theme.dart';
import 'package:ilahi_tefekkur/main.dart';
import 'package:ilahi_tefekkur/features/world/dua_community_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Catalog extends DatabaseService {
  @override
  Future<List<LiveAyahItem>> fetchSurahAyahs(int surahNumber) async => [
        const LiveAyahItem(
            globalNumber: 1,
            numberInSurah: 1,
            surahNumber: 1,
            surahName: 'Fatiha',
            arabicText: 'آية',
            turkishText: 'Ayet',
            audioUrl: ''),
      ];
  @override
  Future<List<BibleVerseItem>> fetchBibleChapter(
          BibleBookMeta book, int chapter) async =>
      [];
}

// Keep layout tests independent of the platform database and account stream.
class _Counter extends StateNotifier<TasbihSessionState>
    implements TasbihSessionNotifier {
  _Counter()
      : super(const TasbihSessionState(
          isLoading: false,
          records: [
            TasbihRecord(
                id: 1,
                title: 'Sübhanallah',
                arabic: 'سُبْحَانَ ٱللَّهِ',
                count: 12345,
                target: 33)
          ],
        ));

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  for (final code in ['tr', 'en', 'ar']) {
    final text = lookupAppLocalizations(Locale(code));
    for (final (size, scale) in [
      (const Size(320, 568), 1.0),
      (const Size(375, 667), 1.6),
      (const Size(667, 320), 1.0),
      (const Size(320, 568), 2.0),
      (const Size(390, 844), 1.0)
    ]) {
      testWidgets('Tab layout $code $size $scale', (tester) async {
        SharedPreferences.setMockInitialValues({});
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        for (final name in [
          'hemanthraj/flutter_compass',
          'com.ilahi.tefekkur/native_bridge'
        ]) {
          tester.binding.defaultBinaryMessenger
              .setMockMethodCallHandler(MethodChannel(name), (_) async => null);
        }
        final notifier = LanguageNotifier();
        await notifier.select(code);
        addTearDown(notifier.dispose);
        await tester.pumpWidget(ProviderScope(
            overrides: [
              communityUserProvider
                  .overrideWith((_) => const Stream<String?>.empty()),
              databaseServiceProvider.overrideWithValue(_Catalog()),
              tasbihSessionProvider.overrideWith((ref) => _Counter())
            ],
            child: MaterialApp(
                locale: Locale(code),
                supportedLocales: AppLocalizations.supportedLocales,
                localizationsDelegates: AppLocalizations.localizationsDelegates,
                home: MediaQuery(
                    data: MediaQueryData(
                        size: size, textScaler: TextScaler.linear(scale)),
                    child: LiquidRootShell(
                        palette: LiquidGlassPalette.forPeriod(
                            PrayerPeriod.imsak))))));
        await tester.pump();
        final shortcut = find.byKey(const ValueKey('quick-dua'));
        if (size.height > 320) {
          for (final id in ['world', 'dua', 'ai']) {
            expect(find.byKey(ValueKey('quick-$id')).hitTestable(),
                findsOneWidget);
          }
          await tester.tap(shortcut);
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 450));
          expect(find.byType(DuaCommunityScreen), findsOneWidget);
          Navigator.of(tester.element(find.byType(DuaCommunityScreen))).pop();
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 450));
        }
        for (final tab in [
          text.quranTab,
          text.dhikr,
          text.tools,
          text.hifz,
          text.plan,
          text.appName
        ]) {
          expect(tester.takeException(), isNull, reason: 'before $tab');
          final lens = find.byKey(const ValueKey('tab-lens'));
          final before = tester.getCenter(lens).dx;
          await tester.tap(find.text(tab).last);
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 58));
          final moving = tester.getCenter(lens).dx;
          await tester.pump(const Duration(milliseconds: 350));
          final target = tester.getCenter(find.text(tab).last).dx;
          expect(tester.getCenter(lens).dx, closeTo(target, 1));
          expect(
              moving,
              inExclusiveRange(before < target ? before : target,
                  before < target ? target : before));
          expect(tester.takeException(), isNull, reason: tab);
          expect(
              tester
                  .widget<IndexedStack>(find.byType(IndexedStack).first)
                  .index,
              [
                text.appName,
                text.quranTab,
                text.dhikr,
                text.tools,
                text.hifz,
                text.plan
              ].indexOf(tab));
          if (tab == text.quranTab && size.height > 320) {
            await tester.ensureVisible(find.text(text.rewardedAdPreferences));
            await tester.pump();
            await tester.tap(find.text(text.rewardedAdPreferences));
            await tester.pump();
            await tester.pump(const Duration(milliseconds: 350));
            expect(find.text(text.disableAds), findsOneWidget);
            Navigator.of(tester.element(find.text(text.cancel).last)).pop();
            await tester.pump();
            await tester.pump(const Duration(milliseconds: 350));
          }
        }
        for (final page in [
          const LiquidGlassPaywallSheet(),
          const QuranAudioPlayerSheet()
        ]) {
          await tester.pumpWidget(ProviderScope(
              key: ValueKey(page.runtimeType),
              child: MaterialApp(
                  locale: Locale(code),
                  supportedLocales: AppLocalizations.supportedLocales,
                  localizationsDelegates:
                      AppLocalizations.localizationsDelegates,
                  home: MediaQuery(
                      data: MediaQueryData(
                          size: size, textScaler: TextScaler.linear(scale)),
                      child: Scaffold(body: page)))));
          await tester.pump();
          expect(tester.takeException(), isNull, reason: page.toString());
        }
        await tester.pumpWidget(const SizedBox());
        await tester.pump(const Duration(seconds: 1));
      });
    }
  }
}
