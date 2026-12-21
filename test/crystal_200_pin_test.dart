import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ilahi_tefekkur/core/services/huzur_api_service.dart';
import 'package:ilahi_tefekkur/core/services/quran_rewarded_ad_service.dart';
import 'package:ilahi_tefekkur/features/world/dua_pin_panel.dart';
import 'package:ilahi_tefekkur/l10n/language.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Session extends HuzurApiService {
  int tickets = 0;
  int starts = 0;
  int reads = 0;
  Completer<void>? wait;
  Future<Map<String, dynamic>> snapshot() async {
    await wait?.future;
    return {
      'id': 'a' * 48,
      'post_id': 'p',
      'ads': 0,
      'remaining': 2,
      'waiting': false,
      'slots': 4,
      'server_ms': 1000,
      'resets_at': 80000000,
      'expires_at': 80000000
    };
  }

  @override
  Future<Map<String, dynamic>> beginDuaPin(String postId, String uid) {
    starts++;
    return snapshot();
  }

  @override
  Future<Map<String, dynamic>> duaPinStatus(String intent, String uid) {
    reads++;
    return snapshot();
  }

  @override
  Future<Map<String, dynamic>> issueDuaPinAd(
      String intent, String uid, int step) async {
    tickets++;
    throw StateError('No real ad allowed in widget tests');
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late _Session api;
  var owner = 'owner';
  setUp(() async {
    owner = 'owner';
    api = _Session();
    SharedPreferences.setMockInitialValues({});
    await QuranRewardedAdService.setAdsAllowed(false);
  });
  tearDown(() => api.close());
  Future<void> open(WidgetTester t, String code) async {
    await t.pumpWidget(ProviderScope(
        overrides: [pinSessionProvider.overrideWithValue(() => owner)],
        child: MaterialApp(
            locale: Locale(code),
            supportedLocales: AppLocalizations.supportedLocales,
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            home: Scaffold(
                body: DuaPinPanel(api: api, uid: 'owner', postId: 'p')))));
    await t.pumpAndSettle();
  }

  Future<void> tap(WidgetTester t, Finder finder) async {
    await t.ensureVisible(finder);
    await t.pumpAndSettle();
    await t.tap(finder);
    await t.pumpAndSettle();
  }

  for (final language in ['tr', 'en', 'ar']) {
    testWidgets(
        '$language opt out, cancel, enable, resume and reopen do not reserve a video',
        (t) async {
      final l = lookupAppLocalizations(Locale(language));
      final enable = find.byKey(const ValueKey('pin-enable'));
      await open(t, language);
      expect(find.byIcon(Icons.play_circle_outline), findsNothing);
      await tap(t, enable);
      await tap(t, find.text(l.cancel));
      expect(await QuranRewardedAdService.adsAllowed(), isFalse);
      await tap(t, enable);
      await tap(
          t,
          find.descendant(
              of: find.byType(AlertDialog), matching: find.text(l.enableAds)));
      expect(await QuranRewardedAdService.adsAllowed(), isTrue);
      expect(find.byIcon(Icons.play_circle_outline), findsOneWidget);
      await t.pumpWidget(const SizedBox());
      await open(t, language);
      expect(find.byIcon(Icons.play_circle_outline), findsOneWidget);
      await QuranRewardedAdService.setAdsAllowed(false);
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await t.pumpAndSettle();
      expect(enable, findsOneWidget);
      expect(api.tickets, 0);
      expect(api.starts, 2);
      expect(api.reads, 1);
      await t.pumpWidget(const SizedBox());
    });
  }
  testWidgets('Late reply after account change cannot expose an action',
      (t) async {
    api.wait = Completer<void>();
    final task = open(t, 'tr');
    owner = 'other';
    api.wait!.complete();
    await task;
    expect(find.byKey(const ValueKey('pin-enable')), findsNothing);
    expect(api.tickets, 0);
    await t.pumpWidget(const SizedBox());
  });
}
