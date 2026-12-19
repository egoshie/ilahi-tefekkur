import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ilahi_tefekkur/core/services/adaptive_release_scope.dart';
import 'package:ilahi_tefekkur/features/world/dua_pin_panel.dart';
import 'package:ilahi_tefekkur/l10n/language.dart';

void main() {
  const feed = <String, dynamic>{
    'capability': 's2s-v2',
    'phase': 'live',
    'verified_pair': true,
    'game_id': '800527360',
    'placement': 'BP_Rewarded_iOS',
    'server_ms': 1000,
    'posts': [],
  };
  final data = <String, dynamic>{
    'id': 'a' * 48,
    'server_ms': 1000,
    'ads': 0,
    'waiting': false,
    'slots': 4,
    'remaining': 2,
    'expires_at': 8000,
    'resets_at': 9000,
  };
  test(
      'Unverified backend, pilot, other game, old contract or mismatched placement stay closed',
      () {
    expect(AdaptiveReleaseScope.prayerPins(feed), isTrue);
    for (final delta in [
      {'capability': 's2s-v1'},
      {'phase': 'pilot', 'can_pin': true},
      {'verified_pair': false},
      {'game_id': 'wrong'},
      {'placement': 'wrong'},
      {'server_ms': 0},
      {'posts': null},
    ]) {
      expect(AdaptiveReleaseScope.prayerPins({...feed, ...delta}), isFalse);
    }
  });
  test(
      'Reject incomplete, stale or extended pins and prevent useless ad starts',
      () {
    expect(DuaPinState.parse(data).canStart, isTrue);
    for (final delta in [
      {'ads': 2},
      {'ads': 2, 'pinned_until': 1000},
      {'ads': 2, 'pinned_until': 18001001},
      {'ads': 2, 'pinned_until': 3500, 'waiting': true},
      {'expires_at': 999},
    ]) {
      expect(
          () => DuaPinState.parse({...data, ...delta}), throwsFormatException);
    }
    for (final delta in [
      {'remaining': 0},
      {'slots': 1},
      {'waiting': true},
      {'ads': 2, 'pinned_until': 3000},
    ]) {
      expect(DuaPinState.parse({...data, ...delta}).canStart, isFalse);
    }
    expect(DuaPinState.parse({...data, 'slots': 1, 'ads': 1}).canStart, isTrue);
  });

  for (final language in ['tr', 'en', 'ar']) {
    testWidgets(
        'Pin panel $language 320pt at large type, explicit actions only',
        (t) async {
      t.view.devicePixelRatio = 1;
      t.view.physicalSize = const Size(320, 568);
      addTearDown(t.view.resetPhysicalSize);
      addTearDown(t.view.resetDevicePixelRatio);
      int taps = 0;
      for (final step in [0, 1, 2]) {
        final state = DuaPinState.parse({
          ...data,
          'slots': 4 - step,
          'ads': step,
          if (step == 2) 'pinned_until': 18001000
        });
        await t.pumpWidget(MaterialApp(
            locale: Locale(language),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: Scaffold(
                body: MediaQuery(
                    data: const MediaQueryData(
                        textScaler: TextScaler.linear(1.8)),
                    child: DuaPinSheet(
                        state: state,
                        busy: false,
                        error: null,
                        onRefresh: () {},
                        onWatch: () {
                          taps++;
                        })))));
        await t.pumpAndSettle();
        expect(t.takeException(), isNull);
        expect(taps, step);
        expect(find.textContaining('$step/2').evaluate(), isNotEmpty);
        final button = find.byIcon(Icons.play_circle_outline);
        if (step < 2) {
          await t.ensureVisible(button);
          await t.pumpAndSettle();
          await t.tap(button);
          await t.pump();
        } else {
          expect(button, findsNothing);
        }
      }
    });
  }
}
