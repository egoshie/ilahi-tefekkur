import 'package:flutter_test/flutter_test.dart';
import 'package:ilahi_tefekkur/features/ai_huzur/assistant_guide.dart';
import 'package:ilahi_tefekkur/features/ai_huzur/history_sources.dart';

void main() {
  test('Specific navigation actions do not bypass authorization', () {
    for (final entry in {
      'Kişisel hafıza': 'memory',
      'Hıfz Pro': 'hifzpro',
      'Zikir Pro': 'zikrpro',
      'Hicri takvim': 'calendar',
      'Story Studio': 'studio',
      'Duayı sabitle': 'community',
    }.entries) {
      expect(GuideAction.forQuestion(entry.key).first.id, entry.value);
      expect(
          GuideAction.fromMessage('[[HUZUR_ACTION:${entry.value}]]', 'Merhaba'),
          isEmpty);
    }
  });

  test('Deferred cloud navigation cannot be opened from chat', () {
    expect(GuideAction.parse('cloudmemory'), isNull);
    expect(
        GuideAction.forQuestion('Hafıza eşitleme')
            .any((a) => a.id == 'cloudmemory'),
        isFalse);
  });

  test('More specific history topic wins without forwarding raw text', () {
    expect(HistoryTopic.forQuestion('Osmanlı tarihi ve Osman Gazi')?.en,
        'Osman I');
    expect(HistoryTopic.forQuestion('İbn Sina kimdir?')?.en, 'Avicenna');
  });
}
