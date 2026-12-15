import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:ilahi_tefekkur/features/ai_huzur/chat_memory.dart';

void main() {
  test('Rejected answers never enter future memory context', () {
    final thread = ChatThread('123', DateTime.now(), [
      const ChatTurn('Yusuf 12:86', 'Incorrect answer', feedback: 'wrong'),
      const ChatTurn('Yusuf 12:86', 'Corrected answer', feedback: 'helpful'),
    ]);
    final restored = ChatThread.fromJson(jsonDecode(jsonEncode(thread)));
    final context = ChatMemory.contextFor([restored], '123', 'Yusuf 12:86');
    expect(context, contains('Corrected answer'));
    expect(context, isNot(contains('Incorrect answer')));
  });
}
