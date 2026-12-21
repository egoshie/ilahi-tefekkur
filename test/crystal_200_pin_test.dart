import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ilahi_tefekkur/core/services/huzur_api_service.dart';
import 'package:ilahi_tefekkur/core/services/quran_rewarded_ad_service.dart';
import 'package:ilahi_tefekkur/features/world/dua_pin_panel.dart';
import 'package:ilahi_tefekkur/l10n/language.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:shared_preferences_platform_interface/shared_preferences_platform_interface.dart';

class _FullStorage extends InMemorySharedPreferencesStore {
  _FullStorage() : super.withData({'flutter.huzur_test_ads_allowed_v1': false});
  @override
  Future<bool> setValue(String valueType, String key, Object value) async =>
      false;
}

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
  Future<void> open(WidgetTester t, String code, {bool wait = true}) async {
    await t.pumpWidget(ProviderScope(
        overrides: [pinSessionProvider.overrideWithValue(() => owner)],
        child: MaterialApp(
            locale: Locale(code),
            supportedLocales: AppLocalizations.supportedLocales,
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            home: Scaffold(
                body: DuaPinPanel(api: api, uid: 'owner', postId: 'p')))));
    if (wait) await t.pumpAndSettle();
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
  testWidgets(
      'Failed consent save reloads the stored opt-out and never requests an ad',
      (t) async {
    final previous = SharedPreferencesStorePlatform.instance;
    addTearDown(() {
      SharedPreferencesStorePlatform.instance = previous;
    });
    SharedPreferencesStorePlatform.instance = _FullStorage();
    final l = lookupAppLocalizations(const Locale('tr'));
    await open(t, 'tr');
    await tap(t, find.byKey(const ValueKey('pin-enable')));
    await tap(
        t,
        find.descendant(
            of: find.byType(AlertDialog), matching: find.text(l.enableAds)));
    expect(find.text(l.couldNotSaveYourAdPreference), findsOneWidget);
    expect(await QuranRewardedAdService.adsAllowed(), isFalse);
    expect(find.byIcon(Icons.play_circle_outline), findsNothing);
    expect(api.tickets, 0);
    await t.pumpWidget(const SizedBox());
  });
  testWidgets('Closing before a slow response does not keep a timer or reserve',
      (t) async {
    api.wait = Completer<void>();
    await open(t, 'tr', wait: false);
    await t.pump();
    expect(api.starts, 1);
    await t.pumpWidget(const SizedBox());
    api.wait!.complete();
    await t.pump(const Duration(seconds: 21));
    expect(api.tickets, 0);
    expect(t.takeException(), isNull);
  });
  testWidgets('Rapid taps open just one choice and never spend a slot',
      (t) async {
    await open(t, 'tr');
    final btn = find.byKey(const ValueKey('pin-enable'));
    await t.ensureVisible(btn);
    await t.pumpAndSettle();
    final target = t.getCenter(btn);
    await t.tapAt(target);
    await t.tapAt(target);
    await t.pumpAndSettle();
    expect(find.byType(AlertDialog), findsOneWidget);
    await tap(t, find.text(lookupAppLocalizations(const Locale('tr')).cancel));
    expect(find.byType(AlertDialog), findsNothing);
    expect(api.tickets, 0);
    await t.pumpWidget(const SizedBox());
  });
  testWidgets('Late reply after account change cannot expose an action',
      (t) async {
    api.wait = Completer<void>();
    await open(t, 'tr', wait: false);
    await t.pump();
    expect(api.starts, 1);
    owner = 'other';
    api.wait!.complete();
    await t.pumpAndSettle();
    expect(find.byKey(const ValueKey('pin-enable')), findsNothing);
    expect(api.tickets, 0);
    await t.pumpWidget(const SizedBox());
  });
}
