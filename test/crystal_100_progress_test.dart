import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:ilahi_tefekkur/core/services/hifz_progress_service.dart';
import 'package:ilahi_tefekkur/core/services/zikir_pro_analytics_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  test(
      'Hifz edits during restoration preserve prior verses and both rapid reviews',
      () async {
    SharedPreferences.setMockInitialValues({
      'huzur_hifz_verse_statuses_v1': jsonEncode({'1:1': 'memorized'})
    });
    final progress = HifzProgressNotifier();
    addTearDown(progress.dispose);
    await Future.wait([
      progress.setVerseStatus(1, 2, HifzVerseStatus.learning),
      progress.setVerseStatus(1, 3, HifzVerseStatus.learning)
    ]);
    expect(progress.state.verseStatuses.keys,
        unorderedEquals(['1:1', '1:2', '1:3']));
    await Future.wait(
        [progress.reviewVerseByKey('1:2'), progress.reviewVerseByKey('1:3')]);
    expect(progress.state.dailyRevisionCount, 2);
  });

  test('disposing while restoring dhikr must not read a disposed notifier',
      () async {
    SharedPreferences.setMockInitialValues({});
    final notifier = ZikirProAnalyticsNotifier();
    final pending = notifier.recordTap('A');
    notifier.dispose();
    await pending;
  });
}
