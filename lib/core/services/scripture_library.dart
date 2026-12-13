import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import '../../l10n/language.dart';
import '../../l10n/readings.dart';
import '../models/v42_models.dart';
import 'offline_sacred_repository.dart';

/// Editions are decoded off the UI thread. Keep only one translation of the
/// Bible in memory. Neither a data connection nor a seeded SQLite DB is needed.
class ScriptureLibrary {
  static Future<List<MushafVerse>>? _quran;
  static String? _edition;
  static Future<List<dynamic>>? _bible;

  static Future<Uint8List> _asset(String name) async {
    final data = await rootBundle.load('assets/scripture/$name.json.gz');
    return data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes);
  }

  static List<dynamic> _decode(Uint8List bytes) =>
      jsonDecode(utf8.decode(gzip.decode(bytes))) as List<dynamic>;

  static List<MushafVerse> _parseQuran(Uint8List bytes) {
    final rows = _decode(bytes);
    if (rows.length != 6236) throw const FormatException();
    return List.generate(
        rows.length, (i) => MushafVerse(i + 1, rows[i] as List));
  }

  static Future<List<MushafVerse>> quran() => _quran ??= _asset('quran')
          .then((b) => compute(_parseQuran, b))
          .timeout(const Duration(seconds: 15))
          .catchError((Object error, StackTrace stack) {
        _quran = null;
        Error.throwWithStackTrace(error, stack);
      });

  static Future<List<dynamic>> bible(String language) {
    if (!const {'en', 'tr', 'ar', 'original'}.contains(language)) {
      throw ArgumentError(language);
    }
    if (_edition != language) {
      _edition = language;
      _bible = null;
    }
    return _bible ??= _asset(language)
        .then((b) => compute(_decode, b))
        .timeout(const Duration(seconds: 15))
        .catchError((Object error, StackTrace stack) {
      if (_edition == language) _bible = null;
      Error.throwWithStackTrace(error, stack);
    });
  }

  // Hebrew chapter boundaries differ from the three translations.
  static int chapterCount(BibleBookMeta book, bool original) => original
      ? switch (book.bookId) { 29 => 4, 39 => 3, _ => book.totalChapters }
      : book.totalChapters;

  static Future<List<BibleVerseItem>> chapter(BibleBookMeta book, int number,
      {bool original = false}) async {
    RangeError.checkValueInInterval(number, 1, chapterCount(book, original));
    final title = bookTitle(book);
    final all = await bible(original ? 'original' : appText.localeName);
    final verses = all[book.bookId - 1]['$number'] as Map?;
    if (verses == null) return [];
    return [
      for (final e in verses.entries)
        BibleVerseItem(
            bookId: book.bookId,
            bookName: title,
            chapter: number,
            verse: int.parse(e.key),
            originalScript: '',
            turkishText: e.value)
    ];
  }
}

class MushafVerse {
  final int id, surah, number, page, juz;
  final String text, tr, en, ar;
  MushafVerse(this.id, List row)
      : surah = row[0],
        number = row[1],
        page = row[2],
        juz = row[3],
        text = row[4],
        tr = row[5],
        en = row[6],
        ar = row[7];
  String meaning(String code) =>
      switch (code) { 'en' => en, 'ar' => ar, _ => tr };
  String get title => surahTitle(
      surah, '${OfflineSacredRepository.kSurahNamesTr[surah - 1]} Sûresi');
  LiveAyahItem toAyah() => LiveAyahItem(
      globalNumber: id,
      numberInSurah: number,
      surahNumber: surah,
      surahName: title,
      arabicText: text,
      turkishText: meaning(appText.localeName),
      audioUrl:
          'https://cdn.islamic.network/quran/audio/128/ar.alafasy/$id.mp3');
}
