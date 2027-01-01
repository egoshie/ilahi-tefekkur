import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ilahi_tefekkur/core/services/community_link.dart';
import 'package:ilahi_tefekkur/core/services/huzur_api_service.dart';
import 'package:ilahi_tefekkur/features/profile/handle_editor.dart';
import 'package:ilahi_tefekkur/features/world/dua_community_panel.dart';
import 'package:ilahi_tefekkur/l10n/language.dart';

const id = '42a03b4a-099b-453f-b839-3ac432110113';
Widget app(Widget home, [String lang = 'tr']) => ProviderScope(
    child: MaterialApp(
        locale: Locale(lang),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: home));

class Inbox extends HuzurApiService {
  int hits = 0;
  bool expired = false;
  @override
  Future<Map<String, dynamic>> getCurrentUser() async => {};
  @override
  Future<Map<String, dynamic>> getDuaPosts({int limit = 30}) async =>
      throw StateError('Never use general feed');
  @override
  Future<Map<String, dynamic>> notificationPrayer(
      String uid, String event) async {
    hits++;
    expect(uid, 'me');
    expect(event, id);
    if (expired) throw const HuzurApiException('Unavailable', statusCode: 404);
    return {
      'posts': [
        {
          'id': id,
          'body': 'Notification target',
          'created_at': '2027-01-01T00:00:00Z',
          'amin_count': 1,
          'is_mine': true
        }
      ],
      'pins': {
        'phase': 'live',
        'capability': 's2s-v2',
        'verified_pair': true,
        'game_id': '800527360',
        'placement': 'BP_Rewarded_iOS',
        'server_ms': 1000,
        'can_pin': true,
        'posts': []
      }
    };
  }
}

void main() {
  test(
      'Apple is not gated on email or relay address. Password still requires verification',
      () {
    expect(mayChooseHandle(['apple.com'], false), isTrue);
    expect(mayChooseHandle(['password'], false), isFalse);
    expect(mayChooseHandle(['password'], true), isTrue);
    expect(mayChooseHandle([], true), isFalse);
  });
  test('only allowlisted local and remote community taps can open an event',
      () {
    for (final type in ['dua_amen', 'dua_comment', 'dua_reply']) {
      CommunityLink.remote({'type': type, 'event_id': id});
      expect(CommunityLink.pending.value, id);
      CommunityLink.pending.value = null;
    }
    CommunityLink.remote({'type': 'unknown', 'event_id': id});
    CommunityLink.local('community:https://invalid.example');
    CommunityLink.local('prayer_time:fajr');
    expect(CommunityLink.pending.value, isNull);
    CommunityLink.local('community:$id');
    expect(CommunityLink.pending.value, id);
    CommunityLink.pending.value = null;
  });
  for (final lang in ['tr', 'en', 'ar']) {
    testWidgets('handle editor respects account change and double tap $lang',
        (t) async {
      t.view.devicePixelRatio = 1;
      t.view.physicalSize = const Size(320, 568);
      addTearDown(t.view.reset);
      int calls = 0;
      final saved = Completer<String?>();
      bool current = true;
      await t.pumpWidget(app(
          HandleEditor(
              initial: 'first',
              current: () => current,
              save: (name) {
                expect(name, 'reader_2');
                calls++;
                return saved.future;
              }),
          lang));
      await t.pumpAndSettle();
      await t.enterText(find.byType(TextField), 'Reader_2');
      await t.scrollUntilVisible(find.byType(FilledButton), 120,
          scrollable: find.byType(Scrollable).first);
      await t.pumpAndSettle();
      await t.tap(find.byType(FilledButton));
      await t.tap(find.byType(FilledButton));
      current = false;
      saved.complete('reader_2');
      await t.pumpAndSettle();
      expect(calls, 1);
      expect(find.byType(HandleEditor), findsOneWidget);
      expect(t.takeException(), isNull);
    });
  }
  for (final expired in [false, true]) {
    testWidgets('tap uses a dedicated authorized lookup, expired=$expired',
        (t) async {
      final api = Inbox()..expired = expired;
      addTearDown(api.close);
      await t.pumpWidget(app(Scaffold(
          body: DuaCommunityPanel(uid: 'me', notificationId: id, api: api))));
      await t.pump();
      await t.pump(const Duration(milliseconds: 100));
      expect(api.hits, 1);
      expect(find.text('Notification target'),
          expired ? findsNothing : findsOneWidget);
      if (expired) expect(find.text(appText.commentGone), findsOneWidget);
      await t.pumpWidget(const SizedBox.shrink());
    });
  }
}
