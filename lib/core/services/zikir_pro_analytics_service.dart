import 'dart:async';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'user_progress_service.dart';

int zikirAnalyticsTotalForDays(
  Map<String, Map<String, int>> history, {
  required int days,
  DateTime? now,
}) {
  final safeDays = days.clamp(1, 365);
  final base = now ?? DateTime.now();
  var total = 0;
  for (var offset = 0; offset < safeDays; offset++) {
    final date = base.subtract(Duration(days: offset));
    final key = huzurIstanbulDayKey(date);
    total += (history[key] ?? const <String, int>{})
        .values
        .fold<int>(0, (sum, value) => sum + value);
  }
  return total;
}

class ZikirProAnalyticsState {
  final Map<String, Map<String, int>> history;
  final bool isLoading;

  const ZikirProAnalyticsState({
    this.history = const {},
    this.isLoading = true,
  });

  int totalForDays(int days, {DateTime? now}) =>
      zikirAnalyticsTotalForDays(history, days: days, now: now);

  int get todayCount => totalForDays(1);

  List<int> get lastSevenDays => List<int>.generate(7, (index) {
        final day = DateTime.now().subtract(Duration(days: 6 - index));
        final key = huzurIstanbulDayKey(day);
        return (history[key] ?? const <String, int>{})
            .values
            .fold<int>(0, (sum, value) => sum + value);
      });

  ZikirProAnalyticsState copyWith({
    Map<String, Map<String, int>>? history,
    bool? isLoading,
  }) =>
      ZikirProAnalyticsState(
        history: history ?? this.history,
        isLoading: isLoading ?? this.isLoading,
      );
}

final zikirProAnalyticsProvider =
    StateNotifierProvider<ZikirProAnalyticsNotifier, ZikirProAnalyticsState>(
        (ref) {
  return ZikirProAnalyticsNotifier();
});

class ZikirProAnalyticsNotifier extends StateNotifier<ZikirProAnalyticsState> {
  static const String _storageKey = 'huzur_zikir_pro_history_v1';
  late final Future<void> _ready;
  Future<void> _writeTail = Future<void>.value();
  static const _limit = Duration(seconds: 8);
  bool _disposed = false;
  bool _failed = false;

  Future<ZikirProAnalyticsState> snapshot() async {
    await _ready;
    await _writeTail.timeout(_limit);
    if (_disposed || _failed || state.isLoading) {
      throw StateError('Dhikr unavailable');
    }
    return state;
  }

  ZikirProAnalyticsNotifier() : super(const ZikirProAnalyticsState()) {
    _ready = _restore();
  }

  Future<void> _restore() async {
    try {
      final prefs = await SharedPreferences.getInstance().timeout(_limit);
      final raw = prefs.getString(_storageKey);
      final decodedHistory = <String, Map<String, int>>{};
      if (raw != null && raw.isNotEmpty) {
        final decoded = jsonDecode(raw);
        if (decoded is Map) {
          for (final dayEntry in decoded.entries) {
            if (dayEntry.key is! String || dayEntry.value is! Map) continue;
            final counts = <String, int>{};
            for (final item in (dayEntry.value as Map).entries) {
              if (item.key is String && item.value is num) {
                final count = (item.value as num).toInt();
                if (count > 0) counts[item.key as String] = count;
              }
            }
            if (counts.isNotEmpty) {
              decodedHistory[dayEntry.key as String] = counts;
            }
          }
        }
      }
      if (!_disposed) {
        state = state.copyWith(history: decodedHistory, isLoading: false);
      }
    } catch (_) {
      _failed = true;
      if (!_disposed) state = state.copyWith(isLoading: false);
    }
  }

  Future<void> recordTap(String title) async {
    final normalized = title.trim().toLowerCase();
    if (normalized.isEmpty || _disposed) return;
    await _ready;
    if (_disposed) return;
    _writeTail = _writeTail.catchError((_) {}).then((_) async {
      final prefs = await SharedPreferences.getInstance().timeout(_limit);
      if (_disposed) return;
      final next = <String, Map<String, int>>{
        for (final entry in state.history.entries)
          entry.key: Map<String, int>.from(entry.value),
      };
      final dayKey = huzurIstanbulDayKey();
      final dayCounts = next.putIfAbsent(dayKey, () => <String, int>{});
      dayCounts[normalized] = (dayCounts[normalized] ?? 0) + 1;

      // Keep a bounded local history; this feature reports the last 30 days.
      final cutoff = DateTime.now().subtract(const Duration(days: 60));
      next.removeWhere((key, _) {
        final date = DateTime.tryParse(key);
        return date == null ||
            date.isBefore(DateTime(cutoff.year, cutoff.month, cutoff.day));
      });

      if (!await prefs
          .setString(_storageKey, jsonEncode(next))
          .timeout(_limit)) {
        throw StateError('Dhikr storage failed');
      }
      _failed = false;
      if (!_disposed) state = state.copyWith(history: next, isLoading: false);
    });
    try {
      await _writeTail;
    } catch (_) {
      _failed = true;
    }
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
