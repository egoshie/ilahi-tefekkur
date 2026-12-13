import 'dart:math';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:ilahi_tefekkur/core/services/verse_rotation.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));
  test(
      'Manual and hourly refresh consume a full shuffled deck before repeating',
      () async {
    final prefs = await SharedPreferences.getInstance();
    final deck = VerseRotation.restore(prefs, random: Random(73));
    int hour = 50000;
    final seen = <int>{};
    for (int i = 0; i < deck.order.length; i++) {
      if (i.isOdd) hour++;
      await deck.update(hour: hour, manual: i.isEven);
      expect(seen.add(deck.at(hour)), isTrue);
    }
    expect(seen.length, greaterThanOrEqualTo(366));
    final reload = VerseRotation.restore(prefs);
    await reload.update(hour: hour);
    expect(reload.at(hour), deck.at(hour));
    await reload.update(hour: hour + deck.order.length);
    expect(reload.at(hour + deck.order.length), isNot(deck.at(hour)));
  });

  test('Bad saved order is repaired, clock reversal excludes recent verses',
      () async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList('inspiration.order.v2', ['-1', 'invalid']);
    final deck = VerseRotation.restore(prefs);
    final seen = <int>{};
    for (final h in [30, 31, 32, 30, 29, 31]) {
      await deck.update(hour: h);
      expect(seen.add(deck.at(h)), isTrue);
    }
  });
}
