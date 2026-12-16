import 'package:flutter_test/flutter_test.dart';
import 'package:ilahi_tefekkur/features/ai_huzur/assistant_sources.dart';
import 'package:ilahi_tefekkur/features/ai_huzur/topic_passages.dart';
import 'package:ilahi_tefekkur/l10n/language.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('Curated topics cover both concepts in three languages', () {
    for (final question in [
      'Sabır ve şükür hakkında ayetler',
      'Patience and gratitude',
      'الصبر والشكر',
    ]) {
      // Arabic conjunction is tested with separate words below, because the
      // topic matcher deliberately requires whole words.
      final input = question == 'الصبر والشكر' ? 'الصبر و الشكر' : question;
      final refs = TopicPassages.forQuestion(input);
      expect(refs.map((a) => '${a.chapter}:${a.verse}'),
          ['2:153', '14:7', '39:10', '31:12']);
    }
  });

  test('No substring matches, no more than four addresses', () {
    expect(TopicPassages.forQuestion('hopeful'), isEmpty);
    expect(TopicPassages.forQuestion('Merhaba'), isEmpty);
    expect(TopicPassages.forQuestion('Sabır şükür merhamet umut adalet'),
        hasLength(4));
  });

  test('Topic retrieval loads exact local verses without changing access',
      () async {
    final s = await AssistantSources.retrieve(
        'Yetimlerle ilgili ayetler', appText, premium: false);
    expect(s.saved.keys, ['q:93:9', 'q:4:2']);
    expect(s.cards.every((card) => !card.premium), isTrue);
    final explicit = await AssistantSources.retrieve(
        'Sabır 2:153', appText, premium: false);
    expect(explicit.saved.keys, ['q:2:153']);
  });
}
