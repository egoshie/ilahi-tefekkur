import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:ilahi_tefekkur/features/ai_huzur/chat_memory.dart';

void main() {
  final now = DateTime.utc(2026, 12, 16);
  ChatThread thread(String id, List<ChatTurn> turns) =>
      ChatThread(id, now, turns);

  test('Unrelated cross-chat content is excluded even when memory is enabled',
      () {
    final current = thread('1', [
      const ChatTurn('Merhaba', 'Current dialogue'),
    ]);
    final related = thread('2', [
      const ChatTurn('Sabır hakkında', 'Relevant dialogue'),
    ]);
    final unrelated = thread('3', [
      const ChatTurn('Benim adım Deniz', 'Private unrelated dialogue'),
      const ChatTurn('Sabırsızlık', 'Substring only'),
    ]);
    final result = ChatMemory.contextFor(
        [current, related, unrelated], '1', 'Sabır nedir?');
    expect(result, contains('Current dialogue'));
    expect(result, contains('Relevant dialogue'));
    expect(result, isNot(contains('Private unrelated dialogue')));
    expect(result, isNot(contains('Substring only')));
    final rows = jsonDecode(result) as List;
    expect(rows.last['answer'], 'Current dialogue');
  });

  test('Name recall is explicit and rejected answers are still excluded', () {
    final old = thread('2', [
      const ChatTurn('Benim adım Deniz', 'Merhaba Deniz'),
      const ChatTurn('Adım Ece', 'Rejected', feedback: 'wrong'),
    ]);
    expect(ChatMemory.contextFor([old], null, 'Adım ne?'), contains('Deniz'));
    expect(ChatMemory.contextFor([old], null, 'Adım ne?'),
        isNot(contains('Rejected')));
    expect(ChatMemory.contextFor([old], null, 'Merhaba'), '[]');
  });

  test('Cross-chat count and serialized context are bounded', () {
    final old =
        thread('2', List.generate(15, (i) => ChatTurn('Sabır $i', 'Yanıt $i')));
    expect(
        jsonDecode(ChatMemory.contextFor([old], null, 'Sabır')), hasLength(4));
    final active = thread(
        '1',
        List.generate(
            20, (i) => ChatTurn('Sabır $i', List.filled(1500, '😀').join())));
    final result = ChatMemory.contextFor([active, old], '1', 'Sabır');
    expect(result.length, lessThanOrEqualTo(12000));
    expect(jsonDecode(result), isNotEmpty);
  });
}
