import 'dart:async';
import 'package:flutter_test/flutter_test.dart';
import 'package:ilahi_tefekkur/features/ai_huzur/adaptive_cloud.dart';
import 'package:ilahi_tefekkur/features/ai_huzur/adaptive_memory.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  const first =
      AdaptiveMemory(enabled: true, detail: 'brief', previousChats: true);
  const update = AdaptiveMemory(enabled: true, learning: 'examples');
  late int rev, calls;
  Object? value;
  var online = true;
  Future<Map<String, dynamic>> remote(
      String uid, Map<String, Object> request) async {
    calls++;
    if (!online) throw StateError('offline');
    if (request['action'] != 'read') {
      expect(request['expectedRevision'], rev);
      rev++;
      value = request['preferences'];
      if (value is Map) {
        expect(
            (value as Map).keys,
            unorderedEquals(
                ['detail', 'format', 'answerLanguage', 'learning']));
      }
    }
    return {'revision': rev, 'preferences': value};
  }

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    online = true;
    rev = 0;
    calls = 0;
    value = null;
  });
  test(
      'No sync without opt-in. Disable while offline clears local and resumes deletion only',
      () async {
    await AdaptiveCloud.reconcile('alice', edit: first, transport: remote);
    expect(calls, 0);
    await AdaptiveCloud.reconcile('alice',
        edit: first, join: true, transport: remote);
    expect((await AdaptiveCloud.forRequest('bob', transport: remote)).enabled,
        isFalse);
    online = false;
    await expectLater(
        AdaptiveCloud.reconcile('alice', eraseAll: true, transport: remote),
        throwsStateError);
    expect((await AdaptiveMemory.read('alice')).enabled, isFalse);
    online = true;
    expect((await AdaptiveCloud.forRequest('alice', transport: remote)).enabled,
        isFalse);
    expect(value, isNull);
  });
  test(
      'Reconnect retries offline change. Remote tombstone prevents stale resurrection',
      () async {
    await AdaptiveCloud.reconcile('a',
        join: true, edit: first, transport: remote);
    online = false;
    await expectLater(
        AdaptiveCloud.reconcile('a', edit: update, transport: remote),
        throwsStateError);
    expect((await AdaptiveCloud.forRequest('a', transport: remote)).context,
        isEmpty);
    online = true;
    expect((await AdaptiveCloud.forRequest('a', transport: remote)).learning,
        'examples');
    rev++;
    value = null;
    await expectLater(
        AdaptiveCloud.reconcile('a', edit: first, transport: remote),
        throwsStateError);
    expect((await AdaptiveMemory.read('a')).enabled, isFalse);
    expect(value, isNull);
  });
  test('Only fresh explicit consent can restart sync after deletion', () async {
    await AdaptiveCloud.reconcile('a',
        join: true, edit: first, transport: remote);
    await AdaptiveCloud.reconcile('a', eraseAll: true, transport: remote);
    final before = calls;
    expect((await AdaptiveCloud.forRequest('a', transport: remote)).enabled,
        isFalse);
    expect(calls, before);
    expect(
        (await AdaptiveCloud.reconcile('a',
                join: true, edit: update, transport: remote))
            ?.learning,
        'examples');
    expect(rev, 3);
  });

  test(
      'Do not silently enable personalization when downloading without consent',
      () async {
    rev = 7;
    value = {'format': 'steps', 'detail': 'brief'};
    await expectLater(
        AdaptiveCloud.reconcile('b', join: true, transport: remote),
        throwsStateError);
    expect((await AdaptiveMemory.read('b')).enabled, isFalse);
    expect(calls, 0);
  });

  test('Late read after logout has no side effects', () async {
    final response = Completer<Map<String, dynamic>>();
    final start = Completer<void>();
    await first.save('ale');
    final task = AdaptiveCloud.reconcile('ale', join: true, transport: (_, __) {
      start.complete();
      return response.future;
    });
    await start.future;
    AdaptiveCloud.cancel('ale');
    await AdaptiveMemory.clear('ale');
    response.complete({'preferences': first.toJson(), 'revision': 2});
    await expectLater(task, throwsStateError);
    expect((await AdaptiveMemory.read('ale')).enabled, isFalse);
  });
}
