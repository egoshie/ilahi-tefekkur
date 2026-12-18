import 'assistant_guide.dart';
import 'history_sources.dart';

/// A bounded editorial index of addresses, not generated religious claims.
/// The actual verse text is always loaded and checked by AssistantSources.
/// This catalog never stores or publishes questions, chats or user feedback.
class TopicPassages {
  static const _topics = [
    (
      'sabir|sabri|sabirla|sabretmek|sabretmenin|patience|الصبر|صبر',
      [(2, 153), (39, 10)]
    ),
    (
      'sukur|sukretmek|sukretmenin|gratitude|thankfulness|الشكر|شكر',
      [(14, 7), (31, 12)]
    ),
    ('merhamet|rahmet|mercy|compassion|الرحمة|رحمة', [(7, 156), (21, 107)]),
    (
      'affetmek|affetmenin|bagislama|forgiveness|pardon|العفو|عفو',
      [(24, 22), (42, 40)]
    ),
    ('tevekkul|reliance on god|trust in god|التوكل|توكل', [(3, 159), (65, 3)]),
    ('tovbe|tevbe|repentance|التوبة|توبة', [(39, 53), (66, 8)]),
    ('adalet|justice|العدل|عدل', [(4, 135), (5, 8)]),
    ('umut|umitsizlik|hope|despair|الامل|اليأس|الياس', [(39, 53), (12, 87)]),
    ('sadaka|charity|الصدقة|صدقة', [(2, 261), (2, 274)]),
    ('oruc|orucun|fasting|الصوم|الصيام', [(2, 183), (2, 185)]),
    ('zorluk|kolaylik|hardship|العسر|اليسر', [(94, 5), (94, 6)]),
    (
      'yetim|yetimler|yetimlerle|yetimlere|orphans|orphan|اليتيم|اليتامى',
      [(93, 9), (4, 2)]
    ),
    ('anne baba|anneye babaya|parents|الوالدين|الوالدان', [(17, 23), (31, 14)]),
    (
      'kardeslik|brotherhood|reconciliation|الاخوة|الإصلاح',
      [(49, 10), (49, 13)]
    ),
    ('emanet|emanetler|trustworthiness|الامانة|الأمانة', [(4, 58), (23, 8)]),
    ('israf|israftan|wastefulness|الاسراف|الإسراف', [(7, 31), (17, 26)]),
  ];

  static bool _matches(String text, String alias) {
    final normalized = fold(alias);
    if (hasTerm(text, normalized)) return true;
    final arabic =
        normalized.runes.every((code) => code >= 0x0600 && code <= 0x06ff);
    return arabic && hasTerm(text, 'و$normalized');
  }

  // Stable numeric identifiers: append new topics, never reorder existing ones.
  static List<int> matchingTopics(String question) {
    final text = fold(question);
    return [
      for (var i = 0; i < _topics.length; i++)
        if (_topics[i].$1.split('|').any((alias) => _matches(text, alias))) i,
    ];
  }

  static List<VerseAddress> forQuestion(String question,
      {Map<int, List<VerseAddress>> reviewed = const {}}) {
    final matches = [
      for (final i in matchingTopics(question))
        {
          for (final a in reviewed[i] ?? const <VerseAddress>[])
            if (a.book == 0 && References.valid(a.chapter, a.verse))
              (a.chapter, a.verse),
          ..._topics[i].$2,
        }.toList(),
    ];
    final addresses = <VerseAddress>{};
    // Interleave topics so a two-topic question gets evidence for both.
    for (var index = 0; index < 4; index++) {
      for (final passages in matches) {
        if (index >= passages.length) continue;
        final (chapter, verse) = passages[index];
        if (References.valid(chapter, verse)) {
          addresses.add((book: 0, chapter: chapter, verse: verse));
        }
        if (addresses.length == 4) return addresses.toList();
      }
    }
    return addresses.toList();
  }
}
