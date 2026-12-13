import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:ilahi_tefekkur/core/data/hourly_verses.g.dart';
import 'package:ilahi_tefekkur/core/services/offline_sacred_repository.dart';
import 'package:ilahi_tefekkur/core/services/database_seeder.dart';
import 'package:ilahi_tefekkur/core/services/scripture_library.dart';
import 'package:ilahi_tefekkur/core/services/global_sacred_search_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('Dashboard and widgets contain only whole, verifiable Quran verses',
      () async {
    final all = await ScriptureLibrary.quran();
    final catalog = jsonDecode(
            File('assets/data/hourly_verses.json').readAsStringSync())['verses']
        as List;
    expect(kHourlyShortVerseCatalog.length, greaterThanOrEqualTo(366));
    expect(catalog.length, kHourlyShortVerseCatalog.length);
    expect(kHourlyWidgetShortVerses, same(kHourlyShortVerseCatalog));
    final index = {for (final v in all) '${v.surah}:${v.number}': v};
    final keys = <String>{};
    for (final v in kHourlyShortVerseCatalog) {
      expect(keys.add(v.ayahKey), isTrue);
      expect(catalog[v.index]['ayahKey'], v.ayahKey);
      final original = index[v.ayahKey]!;
      expect(v.arabicShort, original.text);
      for (final code in ['en', 'tr', 'ar']) {
        expect(v.meaning(code), original.meaning(code));
        expect(v.citation(code), contains(v.ayahKey));
      }
    }
    expect(all.map((e) => e.page).toSet(), hasLength(604));
    expect(all.map((e) => e.juz).toSet(), hasLength(30));
    for (final s in OfflineSacredRepository.getAllSurahMetadata()) {
      expect(all.where((v) => v.surah == s.number), hasLength(s.ayahCount),
          reason: s.nameTurkish);
    }
  });
  test(
      'Every translated edition includes all 66 books and 1189 non-empty chapters',
      () async {
    for (final code in ['tr', 'en', 'ar', 'original']) {
      final all = await ScriptureLibrary.bible(code);
      expect(all, hasLength(66));
      int count = 0;
      for (final book in DatabaseService.kAllBibleBooks) {
        final chapters = all[book.bookId - 1] as Map;
        count += chapters.length;
        expect(chapters.length,
            ScriptureLibrary.chapterCount(book, code == "original"),
            reason: '$code ${book.nameTurkish}');
        for (int i = 1; i <= chapters.length; i++) {
          final verses = chapters['$i'] as Map;
          expect(verses, isNotEmpty);
          expect(verses.values.every((v) => v is String && v.trim().isNotEmpty),
              isTrue);
        }
      }
      expect(count, 1189);
    }
  });
  test('Offline search indexes the Gospels and keeps the free scope Quran-only',
      () async {
    final service = GlobalSacredSearchService();
    expect((await service.search('Yuhanna')).any((r) => r.bibleVerse != null),
        isFalse);
    final results =
        await service.search('Yuhanna İncili 3:16', includeBible: true);
    expect(results.first.bibleVerse!.verse, 16);
    expect(results.first.bibleVerse!.bookId, 43);
    expect(TurkishSearchNormalizer.matches('ٱلرَّحْمَـٰن', 'الرحمن'), isTrue);
  });
}
