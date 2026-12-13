import 'package:flutter/foundation.dart';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

enum HifzVerseStatus { learning, memorized, needsReview }

int hifzSuggestedIntervalDays(
  HifzVerseStatus status, {
  bool afterReview = false,
}) {
  if (afterReview) {
    switch (status) {
      case HifzVerseStatus.learning:
        return 2;
      case HifzVerseStatus.memorized:
        return 7;
      case HifzVerseStatus.needsReview:
        return 1;
    }
  }
  switch (status) {
    case HifzVerseStatus.learning:
      return 1;
    case HifzVerseStatus.memorized:
      return 3;
    case HifzVerseStatus.needsReview:
      return 1;
  }
}

String _hifzDayKey(DateTime value) {
  final year = value.year.toString().padLeft(4, '0');
  final month = value.month.toString().padLeft(2, '0');
  final day = value.day.toString().padLeft(2, '0');
  return '$year-$month-$day';
}

class HifzProgressState {
  final Map<String, String> verseStatuses;
  final Map<String, String> reviewDueDates;
  final int dailyTarget;
  final int dailyRevisionCount;
  final String dailyDate;

  const HifzProgressState({
    this.verseStatuses = const {},
    this.reviewDueDates = const {},
    this.dailyTarget = 5,
    this.dailyRevisionCount = 0,
    this.dailyDate = '',
  });

  String _key(int surah, int ayah) => '$surah:$ayah';

  HifzVerseStatus? statusFor(int surah, int ayah) {
    final value = verseStatuses[_key(surah, ayah)];
    for (final status in HifzVerseStatus.values) {
      if (status.name == value) return status;
    }
    return null;
  }

  bool isTracked(int surah, int ayah) =>
      verseStatuses.containsKey(_key(surah, ayah));

  List<String> get dueReviewKeys {
    final today = _hifzDayKey(DateTime.now());
    final due = reviewDueDates.entries
        .where((entry) => entry.value.compareTo(today) <= 0)
        .toList()
      ..sort((a, b) => a.value.compareTo(b.value));
    return due.map((entry) => entry.key).toList();
  }

  int memorizedCountForSurah(int surah) => verseStatuses.entries
      .where((entry) =>
          entry.key.startsWith('$surah:') &&
          entry.value == HifzVerseStatus.memorized.name)
      .length;

  int get totalMemorized => verseStatuses.values
      .where((value) => value == HifzVerseStatus.memorized.name)
      .length;

  int get totalLearning => verseStatuses.values
      .where((value) => value == HifzVerseStatus.learning.name)
      .length;

  int get totalNeedsReview => verseStatuses.values
      .where((value) => value == HifzVerseStatus.needsReview.name)
      .length;

  HifzProgressState copyWith({
    Map<String, String>? verseStatuses,
    Map<String, String>? reviewDueDates,
    int? dailyTarget,
    int? dailyRevisionCount,
    String? dailyDate,
  }) {
    return HifzProgressState(
      verseStatuses: verseStatuses ?? this.verseStatuses,
      reviewDueDates: reviewDueDates ?? this.reviewDueDates,
      dailyTarget: dailyTarget ?? this.dailyTarget,
      dailyRevisionCount: dailyRevisionCount ?? this.dailyRevisionCount,
      dailyDate: dailyDate ?? this.dailyDate,
    );
  }
}

final hifzProgressProvider =
    StateNotifierProvider<HifzProgressNotifier, HifzProgressState>((ref) {
  return HifzProgressNotifier();
});

class HifzProgressNotifier extends StateNotifier<HifzProgressState> {
  static const String _statusesKey = 'huzur_hifz_verse_statuses_v1';
  static const String _reviewDatesKey = 'huzur_hifz_review_due_dates_v1';
  static const String _targetKey = 'huzur_hifz_daily_target_v1';
  static const String _revisionCountKey = 'huzur_hifz_revision_count_v1';
  static const String _revisionDateKey = 'huzur_hifz_revision_date_v1';

  HifzProgressNotifier() : super(const HifzProgressState()) {
    _restore();
  }

  String _todayKey() {
    final now = DateTime.now();
    return '${now.year.toString().padLeft(4, '0')}-'
        '${now.month.toString().padLeft(2, '0')}-'
        '${now.day.toString().padLeft(2, '0')}';
  }

  Future<void> _restore() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_statusesKey);
      final Map<String, String> statuses = {};

      if (raw != null && raw.isNotEmpty) {
        final decoded = jsonDecode(raw);
        if (decoded is Map) {
          for (final entry in decoded.entries) {
            if (entry.key is String &&
                entry.value is String &&
                HifzVerseStatus.values.any(
                  (status) => status.name == entry.value,
                )) {
              statuses[entry.key as String] = entry.value as String;
            }
          }
        }
      }

      final reviewDates = <String, String>{};
      try {
        final rawReviewDates = prefs.getString(_reviewDatesKey);
        if (rawReviewDates != null && rawReviewDates.isNotEmpty) {
          final decodedDates = jsonDecode(rawReviewDates);
          if (decodedDates is Map) {
            for (final entry in decodedDates.entries) {
              if (entry.key is String &&
                  entry.value is String &&
                  DateTime.tryParse(entry.value as String) != null) {
                reviewDates[entry.key as String] = entry.value as String;
              }
            }
          }
        }
      } catch (_) {
        // Bozuk takvim verisi mevcut ezber kayıtlarının yüklenmesini engellemez.
      }

      for (final entry in statuses.entries) {
        if (reviewDates.containsKey(entry.key)) continue;
        final status = HifzVerseStatus.values.firstWhere(
          (item) => item.name == entry.value,
        );
        reviewDates[entry.key] = _hifzDayKey(
          DateTime.now().add(
            Duration(days: hifzSuggestedIntervalDays(status)),
          ),
        );
      }
      try {
        await prefs.setString(_reviewDatesKey, jsonEncode(reviewDates));
      } catch (_) {
        // Takvim kaydı yazılamasa da Hıfz durumları yüklenmeye devam eder.
      }

      final today = _todayKey();
      final savedDate = prefs.getString(_revisionDateKey) ?? today;
      final revisionCount =
          savedDate == today ? (prefs.getInt(_revisionCountKey) ?? 0) : 0;

      if (!mounted) return;
      state = HifzProgressState(
        verseStatuses: statuses,
        reviewDueDates: reviewDates,
        dailyTarget: (prefs.getInt(_targetKey) ?? 5).clamp(1, 100),
        dailyRevisionCount: revisionCount,
        dailyDate: today,
      );

      if (savedDate != today) {
        await prefs.setString(_revisionDateKey, today);
        await prefs.setInt(_revisionCountKey, 0);
      }
    } catch (error) {
      debugPrint('Local storage: ${error.runtimeType}');
    }
  }

  Future<void> setVerseStatus(
    int surah,
    int ayah,
    HifzVerseStatus? status,
  ) async {
    if (surah < 1 || surah > 114 || ayah < 1 || ayah > 286) return;

    final next = Map<String, String>.from(state.verseStatuses);
    final key = '$surah:$ayah';

    if (status == null) {
      next.remove(key);
    } else {
      next[key] = status.name;
    }

    final nextDueDates = Map<String, String>.from(state.reviewDueDates);
    if (status == null) {
      nextDueDates.remove(key);
    } else {
      final due = DateTime.now().add(
        Duration(days: hifzSuggestedIntervalDays(status)),
      );
      nextDueDates[key] = _hifzDayKey(due);
    }

    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_statusesKey, jsonEncode(next));
    await prefs.setString(_reviewDatesKey, jsonEncode(nextDueDates));
    if (!mounted) return;
    state = state.copyWith(
      verseStatuses: next,
      reviewDueDates: nextDueDates,
    );
  }

  Future<void> reviewVerseByKey(String key) async {
    final parts = key.split(':');
    if (parts.length != 2) return;
    final surah = int.tryParse(parts[0]);
    final ayah = int.tryParse(parts[1]);
    if (surah == null || ayah == null) return;
    final status = state.statusFor(surah, ayah);
    if (status == null) return;

    final nextDueDates = Map<String, String>.from(state.reviewDueDates);
    final nextDue = DateTime.now().add(
      Duration(days: hifzSuggestedIntervalDays(status, afterReview: true)),
    );
    nextDueDates[key] = _hifzDayKey(nextDue);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_reviewDatesKey, jsonEncode(nextDueDates));
    if (!mounted) return;
    state = state.copyWith(reviewDueDates: nextDueDates);
    await recordRevision();
  }

  Future<void> setDailyTarget(int target) async {
    final safeTarget = target.clamp(1, 100);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt(_targetKey, safeTarget);
    if (!mounted) return;
    state = state.copyWith(dailyTarget: safeTarget);
  }

  Future<void> recordRevision() async {
    final prefs = await SharedPreferences.getInstance();
    final today = _todayKey();
    if (!mounted) return;
    final current = state.dailyDate == today ? state.dailyRevisionCount : 0;
    final next = current + 1;

    await prefs.setString(_revisionDateKey, today);
    await prefs.setInt(_revisionCountKey, next);

    if (!mounted) return;
    state = state.copyWith(
      dailyRevisionCount: next,
      dailyDate: today,
    );
  }
}
