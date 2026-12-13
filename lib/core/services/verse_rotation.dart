import 'dart:math';
import 'package:shared_preferences/shared_preferences.dart';
import '../data/hourly_verses.g.dart';

/// A persistent, shuffled circular deck. WidgetKit uses the same UTC hour and
/// offset, including when the app is suspended. Only an explicit refresh skips.
class VerseRotation {
  static const _orderKey = 'inspiration.order.v2';
  static const _historyKey = 'inspiration.history.v2';
  static const _hourKey = 'inspiration.hour.v2';
  static int get hour => DateTime.now().millisecondsSinceEpoch ~/ 3600000;
  final SharedPreferences prefs;
  final List<int> order;
  final List<String> _history;
  int offset;
  int? _lastHour;

  VerseRotation._(
      this.prefs, this.order, this._history, this.offset, this._lastHour);

  factory VerseRotation.restore(SharedPreferences prefs, {Random? random}) {
    const catalog = kHourlyShortVerseCatalog;
    final stored = prefs.getStringList(_orderKey) ?? [];
    final order = stored.map((v) => int.tryParse(v) ?? -1).toList();
    if (order.toSet().length != catalog.length ||
        order.length != catalog.length ||
        order.any((i) => i < 0 || i >= catalog.length)) {
      order
        ..clear()
        ..addAll(List.generate(catalog.length, (i) => i))
        ..shuffle(random);
      prefs.setStringList(_orderKey, order.map((i) => i.toString()).toList());
    }
    return VerseRotation._(prefs, order, prefs.getStringList(_historyKey) ?? [],
        prefs.getInt('hourly_verse_offset') ?? 0, prefs.getInt(_hourKey));
  }

  int at(int hour) => order[(hour + offset) % order.length];
  Future<void> update({required int hour, bool manual = false}) async {
    if (!manual && _lastHour == hour) return;
    if (manual) offset++;
    // A long absence or a clock adjustment can return to a recently read slot.
    while (_history.length > 32) {
      _history.removeAt(0);
    }
    while (_history.contains(kHourlyShortVerseCatalog[at(hour)].ayahKey)) {
      offset++;
    }
    _lastHour = hour;
    _history.add(kHourlyShortVerseCatalog[at(hour)].ayahKey);
    if (_history.length > 32) _history.removeAt(0);
    offset %= order.length;
    await Future.wait([
      prefs.setStringList(_historyKey, List.of(_history)),
      prefs.setInt(_hourKey, hour),
      prefs.setInt('hourly_verse_offset', offset)
    ]);
  }
}
