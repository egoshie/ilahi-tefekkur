import '../../l10n/readings.dart';
import '../../l10n/language.dart';
import 'scripture_library.dart';
import 'package:flutter/foundation.dart';

import '../models/v42_models.dart';
import 'database_seeder.dart';
import 'offline_sacred_repository.dart';

class GlobalSacredSearchResult {
  final String tradition;
  final String title;
  final String reference;
  final String text;
  final String originalText;
  final int? surahNumber;
  final LiveAyahItem? ayah;
  final BibleVerseItem? bibleVerse;

  const GlobalSacredSearchResult({
    required this.tradition,
    required this.title,
    required this.reference,
    required this.text,
    this.originalText = '',
    this.surahNumber,
    this.ayah,
    this.bibleVerse,
  });
}

typedef _Query = ({
  String term,
  String lang,
  List<MushafVerse> quran,
  List<dynamic> books,
  List<String> titles,
  List<String> surahs,
  int limit
});
typedef _Hit = ({int book, int chapter, int verse, String text});

class GlobalSacredSearchService {
  // Only the original Arabic text is evidence for a visual transcript.
  // Scan until a second exact word-boundary match disproves uniqueness.
  static int? uniqueArabicIndex(
      ({String term, List<MushafVerse> verses}) query) {
    final term = TurkishSearchNormalizer.normalize(query.term);
    if (term.length < 24 ||
        term.length > 200 ||
        term.split(' ').length < 5 ||
        !RegExp(r'^[\u0621-\u063a\u0641-\u064a ]+$').hasMatch(term)) {
      return null;
    }
    int? found;
    for (var i = 0; i < query.verses.length; i++) {
      final normalized =
          TurkishSearchNormalizer.normalize(query.verses[i].text);
      if (!(' $normalized ').contains(' $term ')) continue;
      if (found != null) return null;
      found = i;
    }
    return found;
  }

  Future<MushafVerse?> uniqueArabicVerse(String transcript) async {
    final all = await ScriptureLibrary.quran();
    final index =
        await compute(uniqueArabicIndex, (term: transcript, verses: all));
    return index == null ? null : all[index];
  }

  static List<_Hit> _match(_Query q) {
    final term = TurkishSearchNormalizer.normalize(q.term);
    if (term.isEmpty) return [];
    final hits = <_Hit>[];
    final titles = <_Hit>[];
    bool match(String s) => TurkishSearchNormalizer.normalize(s).contains(term);
    for (final verse in q.quran) {
      final name = q.surahs[verse.surah - 1];
      if (verse.number == 1 && match(name)) {
        titles.add((book: 0, chapter: verse.surah, verse: 0, text: ''));
      }
      if (match(
          '${verse.surah}:${verse.number} $name ${verse.number} ${verse.meaning(q.lang)} ${verse.text}')) {
        hits.add((book: 0, chapter: verse.surah, verse: verse.id, text: ''));
        if (hits.length >= q.limit) break;
      }
    }
    final bible = <_Hit>[];
    for (int i = 0; i < q.books.length && bible.length < q.limit; i++) {
      final chapters = q.books[i] as Map;
      for (final c in chapters.entries) {
        final chapter = int.parse(c.key);
        for (final v in (c.value as Map).entries) {
          if (match('${q.titles[i]} $chapter:${v.key} ${v.value}')) {
            bible.add((
              book: i + 1,
              chapter: chapter,
              verse: int.parse(v.key),
              text: v.value as String
            ));
            if (bible.length >= q.limit) break;
          }
        }
        if (bible.length >= q.limit) break;
      }
    }
    // A common word in the Quran must not crowd all Bible results out.
    return [
      ...titles,
      for (int i = 0;
          i < q.limit && (i < hits.length || i < bible.length);
          i++) ...[if (i < hits.length) hits[i], if (i < bible.length) bible[i]]
    ].take(q.limit).toList();
  }

  Future<List<GlobalSacredSearchResult>> search(String query,
      {bool includeBible = false, int limit = 80}) async {
    if (query.trim().length < 2) return [];
    final t = appText;
    final names = OfflineSacredRepository.getAllSurahMetadata()
        .map((s) => s.nameTurkish)
        .toList();
    final titles = DatabaseService.kAllBibleBooks.map(bookTitle).toList();
    final all = await ScriptureLibrary.quran();
    final books =
        includeBible ? await ScriptureLibrary.bible(t.localeName) : <dynamic>[];
    final found = await compute(_match, (
      term: query,
      lang: t.localeName,
      quran: all,
      books: books,
      titles: titles,
      surahs: names,
      limit: limit
    ));
    return found.map((v) {
      if (v.book == 0) {
        final name = names[v.chapter - 1];
        if (v.verse == 0) {
          return GlobalSacredSearchResult(
              tradition: t.quran,
              title: name,
              reference: t.holyQuran,
              text: t.openThisSurah,
              surahNumber: v.chapter);
        }
        final ayah = all[v.verse - 1].toAyah();
        return GlobalSacredSearchResult(
            tradition: t.quran,
            title: t.verseCaption(name, ayah.numberInSurah),
            reference: '$name ${ayah.numberInSurah}',
            text: ayah.turkishText,
            originalText: ayah.arabicText,
            surahNumber: v.chapter,
            ayah: ayah);
      }
      final title = titles[v.book - 1];
      final ref = '$title ${v.chapter}:${v.verse}';
      return GlobalSacredSearchResult(
          tradition: v.book <= 39 ? t.torahBooksShort : t.gospelBooksShort,
          title: ref,
          reference: ref,
          text: v.text,
          bibleVerse: BibleVerseItem(
              bookId: v.book,
              bookName: title,
              chapter: v.chapter,
              verse: v.verse,
              originalScript: '',
              turkishText: v.text));
    }).toList();
  }
}
