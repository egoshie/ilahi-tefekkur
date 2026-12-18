import 'package:flutter_test/flutter_test.dart';
import 'package:ilahi_tefekkur/features/ai_huzur/reviewed_sources.dart';
import 'package:ilahi_tefekkur/features/ai_huzur/topic_passages.dart';
import 'package:ilahi_tefekkur/features/ai_huzur/assistant_sources.dart';
import 'package:ilahi_tefekkur/l10n/language.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('Reviewed addresses are bounded, validated and topic-specific',
      () async {
    final reviewed = ReviewedSources.decode([
      {
        'topic': 0,
        'refs': [
          {'chapter': 2, 'verse': 155},
          {'chapter': 2, 'verse': 287},
        ]
      },
      {'topic': 99, 'refs': []},
    ]);
    expect(reviewed.keys, [0]);
    expect(reviewed[0], hasLength(1));
    expect(TopicPassages.forQuestion('Sabır', reviewed: reviewed).first.verse,
        155);
    expect(
        TopicPassages.forQuestion('Şükür', reviewed: reviewed).first.verse, 7);
    final study = await AssistantSources.retrieve('Sabır', appText,
        premium: false, reviewed: reviewed);
    expect(study.saved, contains('q:2:155'));
    final exact = await AssistantSources.retrieve('Sabır 2:153', appText,
        premium: false, reviewed: reviewed);
    expect(exact.saved.keys, ['q:2:153']);
  });
}
