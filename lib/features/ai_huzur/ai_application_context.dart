import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:html/parser.dart' as html;

import '../../core/services/database_seeder.dart';
import '../../core/services/global_sacred_search_service.dart';
import '../../core/services/offline_sacred_repository.dart';
import '../../l10n/readings.dart';

/// Public documents and bounded scripture excerpts only; never load private
/// account data, purchase proofs, application secrets or arbitrary files.
class AiApplicationContext {
  static String _norm(String value) =>
      TurkishSearchNormalizer.normalize(value);

  static const _legalWords = [
    'gizlilik', 'kosullar', 'sozlesme', 'privacy', 'terms', 'policy',
    'personal data', 'veri', 'reklam', 'abonelik', 'refund', 'premium',
    'hesap sil', 'account deletion', 'ads', 'consent', 'izin',
    'خصوصية', 'شروط', 'بيانات', 'اشتراك', 'إعلانات',
  ];
  static const _bibleWords = [
    'tevrat', 'incil', 'karsilastir', 'bible', 'torah', 'gospel',
    'testament', 'compare', 'التوراة', 'الإنجيل', 'مقارنة',
  ];

  static Future<String> retrieve(String question) async {
    final normalized = _norm(question);
    final out = <String, dynamic>{};
    if (_legalWords.any((word) => normalized.contains(_norm(word)))) {
      final documents = <String, dynamic>{};
      for (final path in const ['docs/privacy.html', 'docs/eula.html']) {
        try {
          final raw = await rootBundle.loadString(path)
              .timeout(const Duration(seconds: 4));
          final parsed = html.parse(raw);
          final article = parsed.querySelector('.glass-card');
          if (article == null) continue;
          article.querySelector('nav')?.remove();
          final rows = article.querySelectorAll('h1,h2,h3,p,li')
              .map((e) => e.text.trim())
              .where((s) => s.isNotEmpty)
              .toList();
          final tokens = normalized.split(RegExp(r'[^\p{L}\p{N}]+', unicode: true))
              .where((s) => s.length >= 4).take(12).toSet();
          final ranked = rows.map((row) => (
            text: row,
            score: tokens.where(_norm(row).contains).length
          )).toList()
            ..sort((a, b) => b.score.compareTo(a.score));
          documents[path] = [
            ...rows.take(2),
            for (final row in ranked.take(8)) row.text,
          ].toSet().toList();
        } catch (_) {
          documents[path] = {'unavailable': true};
        }
      }
      out['bundledLegalDocuments'] = documents;
    }
    final books = DatabaseService.kAllBibleBooks
        .where((book) => _norm(bookTitle(book)).length >= 4 &&
            normalized.contains(_norm(bookTitle(book))))
        .toList();
    if (_bibleWords.any((word) => normalized.contains(_norm(word))) ||
        books.isNotEmpty) {
      final topics = localizedTopics(DatabaseService.kCrossReferenceTopics);
      final terms = normalized.split(RegExp(r'[^\p{L}\p{N}]+', unicode: true))
          .where((s) => s.length >= 4 && !_bibleWords.contains(s))
          .take(12).toSet();
      final ranked = topics.map((topic) => (
        topic: topic,
        score: terms.where(_norm('${topic.topic} ${topic.summary}').contains).length,
      )).toList()
        ..sort((a, b) => b.score.compareTo(a.score));
      out['comparisonReadingNotes'] = [
        for (final row in ranked.where((r) => r.score > 0).take(3))
          {
            'topic': row.topic.topic,
            'summary': row.topic.summary,
            'quranReference': row.topic.quranKey,
            'torahReference': row.topic.torahRef,
            'gospelReference': row.topic.gospelRef,
            'kind': 'reading notes, not verbatim quotations',
          }
      ];
      final excerpts = <Map<String, String>>[];
      try {
        final queryTerms = [
          for (final book in books.take(2)) bookTitle(book),
          ...terms.where((s) => !const {
            'suresi', 'ayet', 'ayetinde', 'nedir', 'nasil', 'hakkinda',
            'acikla', 'kuran', 'kerim', 'what', 'about',
          }.contains(s)).take(2),
        ].toSet().take(3);
        for (final term in queryTerms) {
          final found = await GlobalSacredSearchService()
              .search(term, includeBible: true, limit: 20)
              .timeout(const Duration(seconds: 6));
          for (final item in found.where((r) => r.bibleVerse != null).take(4)) {
            if (excerpts.any((e) => e['reference'] == item.reference)) continue;
            excerpts.add({'reference': item.reference, 'translation': item.text});
          }
        }
      } catch (_) {
        out['bibleSearchIncomplete'] = true;
      }
      out['bibleExcerpts'] = excerpts.take(8).toList();
    }
    return jsonEncode(out);
  }
}
