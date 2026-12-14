import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:ilahi_tefekkur/core/services/scripture_library.dart';
import 'package:ilahi_tefekkur/features/ai_huzur/ai_quran_context.dart';
import 'package:ilahi_tefekkur/features/ai_huzur/ai_wikipedia_context.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('Quran reference bounds cover real chapter lengths', () {
    expect(AiQuranContext.validReference(12, 86), isTrue);
    expect(AiQuranContext.validReference(12, 92), isTrue);
    expect(AiQuranContext.validReference(94, 8), isTrue);
    expect(AiQuranContext.validReference(94, 9), isFalse);
    expect(AiQuranContext.validReference(0, 1), isFalse);
    expect(AiQuranContext.validReference(115, 1), isFalse);
  });

  test('Turkish chapter aliases and invalid verse are recognized', () {
    expect(AiQuranContext.namedSurahs('İnşirah Suresi'), contains(94));
    expect(AiQuranContext.references('İnşirah Suresinin 9. ayeti'),
        contains((surah: 94, verse: 9)));
  });

  test('Grounding retrieves exact Yusuf verses from bundled data', () async {
    final all = await ScriptureLibrary.quran();
    expect(all, hasLength(6236));
    final evidence = jsonDecode(AiQuranContext.buildFromRows(
        'Yusuf 12:86 ve 12:92', 'tr', all)) as Map;
    final rows = evidence['passages'] as List;
    for (final n in [86, 92]) {
      final actual = all.singleWhere((v) => v.surah == 12 && v.number == n);
      expect(rows.any((r) =>
          r['surah'] == 12 && r['verse'] == n &&
          r['translation'] == actual.meaning('tr')), isTrue);
    }
    expect(rows.length, lessThanOrEqualTo(18));
  });

  test('Invalid verse is not fabricated in retrieved evidence', () {
    final evidence = jsonDecode(AiQuranContext.buildFromRows(
        'İnşirah Suresinin 9. ayeti', 'tr', [])) as Map;
    expect(evidence['invalidReferences'], contains({'surah': 94, 'verse': 9}));
    expect(evidence['passages'], isEmpty);
  });

  test('Wikipedia request contains only the selected public topic', () {
    final url = AiWikipediaContext.requestUri('Osmanlı tarihi', 'tr');
    expect(url.host, 'tr.wikipedia.org');
    expect(url.scheme, 'https');
    expect(url.queryParameters['gsrsearch'], 'Osmanlı tarihi');
    expect(AiWikipediaContext.validTopic('name@example.com'), isFalse);
    expect(AiWikipediaContext.validTopic('12345678901'), isFalse);
    expect(AiWikipediaContext.validTopic('https://example.com'), isFalse);
  });

  test('Wikipedia source links use fixed host and numeric page id', () {
    final rows = AiWikipediaContext.parse(jsonEncode({
      'query': {'pages': [
        {'pageid': 42, 'title': 'Public history', 'extract': 'Public summary',
         'url': 'https://example.com'},
        {'pageid': -1, 'title': 'Invalid', 'extract': 'Ignore'}
      ]}
    }), 'en');
    expect(rows, hasLength(1));
    expect(rows.single.url, 'https://en.wikipedia.org/w/index.php?curid=42');
  });
}
