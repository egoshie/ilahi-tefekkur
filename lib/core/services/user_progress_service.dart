import 'package:flutter/foundation.dart';
import 'dart:convert';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../models/v42_models.dart';

String huzurIstanbulDayKey([DateTime? value]) {
  final instant =
      (value ?? DateTime.now()).toUtc().add(const Duration(hours: 3));

  final year = instant.year.toString().padLeft(4, "0");
  final month = instant.month.toString().padLeft(2, "0");
  final day = instant.day.toString().padLeft(2, "0");

  return "$year-$month-$day";
}

String huzurDailyDhikrStorageKey() {
  return "v42_daily_dhikr_${huzurIstanbulDayKey()}";
}

final userProgressProvider =
    StateNotifierProvider<UserProgressNotifier, UserProgressState>((ref) {
  return UserProgressNotifier();
});

class UserProgressNotifier extends StateNotifier<UserProgressState> {
  UserProgressNotifier() : super(const UserProgressState()) {
    _pending = _loadFromPrefs().catchError((Object e) {
      debugPrint('Reading progress: ${e.runtimeType}');
    });
  }

  late Future<void> _pending;
  bool _loaded = false;

  // Reads and writes must observe the last committed snapshot. In particular
  // two fast taps must not both overwrite a list restored at startup.
  Future<void> _enqueue(Future<void> Function() write) {
    return _pending = _pending.then((_) async {
      if (!mounted) return;
      if (!_loaded) await _loadFromPrefs();
      if (mounted) await write();
    }).catchError((Object e) {
      debugPrint('Saving progress: ${e.runtimeType}');
    });
  }

  Future<void> _loadFromPrefs() async {
    final prefs = await SharedPreferences.getInstance()
        .timeout(const Duration(seconds: 5));
    final savedSchema = prefs.getInt('v42_schema_version') ??
        UserProgressState.currentSchemaVersion;

    LastReadPosition? lastRead;
    final rawLastRead = prefs.getString('v42_last_read');
    if (rawLastRead != null && rawLastRead.isNotEmpty) {
      try {
        lastRead = LastReadPosition.fromJson(
            Map<String, dynamic>.from(jsonDecode(rawLastRead) as Map));
      } catch (error) {
        debugPrint('Local storage: ${error.runtimeType}');
      }
    }

    final List<SavedVerseRef> favs = [];
    final rawFavs = prefs.getStringList('v42_favorites') ?? const [];
    for (final item in rawFavs) {
      try {
        favs.add(SavedVerseRef.fromJson(
            Map<String, dynamic>.from(jsonDecode(item) as Map)));
      } catch (error) {
        debugPrint('Local storage: ${error.runtimeType}');
      }
    }

    final List<SavedVerseRef> bms = [];
    final rawBms = prefs.getStringList('v42_bookmarks') ?? const [];
    for (final item in rawBms) {
      try {
        bms.add(SavedVerseRef.fromJson(
            Map<String, dynamic>.from(jsonDecode(item) as Map)));
      } catch (error) {
        debugPrint('Local storage: ${error.runtimeType}');
      }
    }

    final legacyDailyDhikr = prefs.getInt("v42_daily_dhikr");
    if (legacyDailyDhikr != null &&
        !prefs.containsKey("v42_legacy_dhikr_total")) {
      await prefs
          .setInt("v42_legacy_dhikr_total", legacyDailyDhikr)
          .timeout(const Duration(seconds: 5));
    }
    final dailyDhikr = prefs.getInt(huzurDailyDhikrStorageKey()) ?? 0;
    if (!mounted) return;
    _loaded = true;
    state = UserProgressState(
      schemaVersion: savedSchema,
      lastRead: lastRead,
      favorites: favs,
      bookmarks: bms,
      dailyDhikrCount: dailyDhikr,
    );
  }

  Future<void> saveLastRead(LastReadPosition pos) => _enqueue(() async {
        final prefs = await SharedPreferences.getInstance()
            .timeout(const Duration(seconds: 5));
        await prefs
            .setString('v42_last_read', jsonEncode(pos.toJson()))
            .timeout(const Duration(seconds: 5));
        if (!mounted) return;
        state = state.copyWith(lastRead: pos);
      });

  Future<void> toggleFavorite(SavedVerseRef ref) => _enqueue(() async {
        final prefs = await SharedPreferences.getInstance()
            .timeout(const Duration(seconds: 5));
        if (!mounted) return;
        final exists = state.favorites.any((e) => e.key == ref.key);
        final updated = exists
            ? state.favorites.where((e) => e.key != ref.key).toList()
            : [ref, ...state.favorites];
        await prefs
            .setStringList(
              'v42_favorites',
              updated.map((e) => jsonEncode(e.toJson())).toList(),
            )
            .timeout(const Duration(seconds: 5));
        if (!mounted) return;
        state = state.copyWith(favorites: updated);
      });

  Future<void> toggleBookmark(SavedVerseRef ref) => _enqueue(() async {
        final prefs = await SharedPreferences.getInstance()
            .timeout(const Duration(seconds: 5));
        if (!mounted) return;
        final exists = state.bookmarks.any((e) => e.key == ref.key);
        final updated = exists
            ? state.bookmarks.where((e) => e.key != ref.key).toList()
            : [ref, ...state.bookmarks];
        await prefs
            .setStringList(
              'v42_bookmarks',
              updated.map((e) => jsonEncode(e.toJson())).toList(),
            )
            .timeout(const Duration(seconds: 5));
        if (!mounted) return;
        state = state.copyWith(bookmarks: updated);
      });

  Future<void> incrementDailyDhikr([int delta = 1]) async {
    if (delta == 0) return;

    final prefs = await SharedPreferences.getInstance()
        .timeout(const Duration(seconds: 5));
    final key = huzurDailyDhikrStorageKey();
    final current = prefs.getInt(key) ?? 0;
    final next = (current + delta).clamp(0, 9999999);

    await prefs.setInt(key, next);
    if (!mounted) return;
    state = state.copyWith(dailyDhikrCount: next);
  }
}
