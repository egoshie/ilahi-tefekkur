import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ilahi_tefekkur/core/services/app_startup_service.dart';
import 'package:ilahi_tefekkur/features/profile/ios_accounts.dart';
import 'package:ilahi_tefekkur/l10n/language.dart';

void main() {
  test('a slot transition is valid only for the original pair and epoch', () {
    bool accepts(String? a, String? b, String? current, String? stored, {int epoch = 4}) =>
        AppStartupService.canSwitch(expectedEpoch: 4, currentEpoch: epoch,
          previous: a, next: b, current: current, stored: stored);
    expect(accepts('a', 'b', 'a', 'b'), isTrue);
    expect(accepts('b', 'a', 'b', 'a'), isTrue);
    expect(accepts('a', null, 'a', null), isTrue);
    expect(accepts(null, 'a', null, 'a'), isTrue);
    expect(accepts('a', 'b', 'a', 'c'), isFalse);
    expect(accepts('a', 'b', 'b', 'a'), isFalse);
    expect(accepts('a', 'b', 'a', 'b', epoch: 5), isFalse);
    expect(accepts('a', 'a', 'a', 'a'), isFalse);
    expect(accepts(null, null, null, null), isFalse);
  });

  test('handles are canonical and cannot contain an email or lookalikes', () {
    expect(normalizeHandle('  Seher_94 '), 'seher_94');
    for (final value in ['a', 'a.b', 'mehmet@example.org', 'аbc', 'a/b',
                         'a' * 25, 'hello🙂', 'two words']) {
      expect(normalizeHandle(value), isNull);
    }
    expect(normalizeHandle('a' * 24), 'a' * 24);
    expect(accountHint('example@example.org'), 'e•••');
    expect(accountHint(''), isNull);
    expect(accountHint(null), isNull);
  });

  for (final width in [320.0, 430.0]) {
    testWidgets('email registration and reset on width $width', (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = Size(width, 730);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(const MaterialApp(home: Scaffold(
        body: Center(child: AccountAccess(enabled: true)),
      )));
      await tester.tap(find.byType(OutlinedButton));
      await tester.pumpAndSettle();
      expect(find.byType(TextField), findsNWidgets(2));
      expect(tester.widget<TextField>(find.byType(TextField).last).obscureText, isTrue);
      await tester.tap(find.text(appText.iosForgot));
      await tester.pumpAndSettle();
      expect(find.byType(TextField), findsOneWidget);
      await tester.tap(find.text(appText.iosLogin));
      await tester.pumpAndSettle();
      await tester.tap(find.text(appText.iosNew));
      await tester.pumpAndSettle();
      expect(find.byType(TextField), findsNWidgets(3));
      await tester.enterText(find.byType(TextField).at(1), 'test_user');
      await tester.enterText(find.byType(TextField).last, '12');
      await tester.ensureVisible(find.byType(FilledButton));
      await tester.tap(find.byType(FilledButton));
      await tester.pumpAndSettle();
      expect(find.text(appText.iosPasswordRule), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }
}
