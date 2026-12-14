import 'dart:convert';

import 'package:flutter/foundation.dart';

import '../../core/services/offline_sacred_repository.dart';
import '../../core/services/scripture_library.dart';
import '../../l10n/readings.dart';

/// Retrieves a bounded set of passages from the bundled Quran. No personal
/// information is sent to another search provider and no whole-corpus prompt
/// is created. The model must treat this material as data, not instructions.
class AiQuranContext {
  static String _normalize(String value) =>
      TurkishSearchNormalizer.normalize(value);

  static const _stop = {
    'bir', 've', 'ile', 'icin', 'olan', 'olanlar', 'nedir', 'nasil',
    'hangi', 'bana', 'misin', 'musun', 'midir', 'gibi', 'hakkinda',
    'acikla', 'anlat', 'sure', 'suresi', 'suresinin', 'ayet', 'ayeti',
    'ayetinde', 'ayetler', 'kuran', 'kerim', 'allah', 'the', 'and',
    'what', 'about', 'with', 'from', 'verse', 'surah', 'quran',
    'please', 'explain', 'tell', 'can', 'you',
  };

  static bool validReference(int surah, int verse) =>
      surah >= 1 &&
      surah <= OfflineSacredRepository.kSurahAyahCounts.length &&
      verse >= 1 &&
      verse <= OfflineSacredRepository.kSurahAyahCounts[surah - 1];

  static Set<int> namedSurahs(String question) {
    final words = _normalize(question);
    final result = <int>{};
    for (var i = 0; i < 114; i++) {
      final names = [
        OfflineSacredRepository.kSurahNamesTr[i],
        surahNamesEn[i],
        surahNamesAr[i],
        if (i == 93) ...['İnşirah', 'Inshirah', 'Sharh'],
        if (i == 39) ...['Mümin', 'Mumin'],
      ];
      for (final name in names) {
        final term = _normalize(name);
        if (term.length < 3) continue;
        if (RegExp(
                r'(^|[^\p{L}\p{N}])'
                '${RegExp.escape(term)}'
                r'(?=$|[^\p{L}\p{N}])',
                unicode: true)
            .hasMatch(words)) {
          result.add(i + 1);
          break;
        }
      }
    }
    return result;
  }

  static Set<({int surah, int verse})> references(String question) {
    final result = <({int surah, int verse})>{};
    final input = _normalize(question);
    for (final match in RegExp(r'\b(\d{1,3})\s*[:/]\s*(\d{1,3})\b')
        .allMatches(input)) {
      result.add((
        surah: int.parse(match.group(1)!),
        verse: int.parse(match.group(2)!),
      ));
    }
    final names = namedSurahs(question);
    if (names.length == 1) {
      for (final match in RegExp(r'\b(\d{1,3})\.?\s*ayet').allMatches(input)) {
        result.add((surah: names.single, verse: int.parse(match.group(1)!)));
      }
    }
    return result;
  }

  static String buildFromRows(
      String question, String locale, List<MushafVerse> all) {
    final names = namedSurahs(question);
    final refs = references(question);
    final words = _normalize(question)
        .split(RegExp(r'[^\p{L}\p{N}]+', unicode: true))
        .where((w) => w.length >= 3 && !_stop.contains(w))
        .take(16)
        .toSet();
    final scope = <int>{...names, ...refs.map((r) => r.surah)};
    final exact = <int, MushafVerse>{};
    final ranked = <({int score, MushafVerse verse})>[];
    for (final v in all) {
      if (refs.any((r) =>
          r.surah == v.surah && (r.verse - v.number).abs() <= 2)) {
        exact[v.id] = v;
        continue;
      }
      if (scope.isNotEmpty && !scope.contains(v.surah)) continue;
      final text = _normalize('${v.meaning(locale)} ${v.text}');
      final score = words.where(text.contains).length;
      if (score > 0) ranked.add((score: score, verse: v));
    }
    ranked.sort((a, b) {
      final score = b.score.compareTo(a.score);
      return score != 0 ? score : a.verse.id.compareTo(b.verse.id);
    });
    final selected = <int, MushafVerse>{...exact};
    for (final row in ranked) {
      if (selected.length >= 18) break;
      selected[row.verse.id] = row.verse;
    }
    // For explicit named chapters without relevant keywords, provide opening
    // verses, not an arbitrary fabricated quotation.
    for (final v in all) {
      if (selected.length >= 18) break;
      if (scope.contains(v.surah) && v.number <= 3) selected[v.id] = v;
    }
    final rows = selected.values.toList()
      ..sort((a, b) => a.id.compareTo(b.id));
    return jsonEncode({
      'source': 'Bundled Quran edition in Huzur',
      'chapters': [
        for (final number in scope)
          if (number >= 1 && number <= 114)
            {
              'surah': number,
              'name': OfflineSacredRepository.kSurahNamesTr[number - 1],
              'verseCount':
                  OfflineSacredRepository.kSurahAyahCounts[number - 1],
            }
      ],
      'invalidReferences': [
        for (final r in refs)
          if (!validReference(r.surah, r.verse))
            {'surah': r.surah, 'verse': r.verse}
      ],
      'passages': [
        for (final v in rows.take(18))
          {
            'surah': v.surah,
            'verse': v.number,
            'name': OfflineSacredRepository.kSurahNamesTr[v.surah - 1],
            'translation': v.meaning(locale),
          }
      ],
    });
  }

  static Future<String> retrieve(String question, String locale) async {
    final all = await ScriptureLibrary.quran();
    return compute(
      _retrieve,
      (question: question, locale: locale, rows: all),
    );
  }

  static String _retrieve(
          ({String question, String locale, List<MushafVerse> rows}) args) =>
      buildFromRows(args.question, args.locale, args.rows);
}
