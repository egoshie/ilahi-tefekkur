import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ilahi_tefekkur/core/services/huzur_api_service.dart';
import 'package:ilahi_tefekkur/core/services/ios_account_service.dart';
import 'package:ilahi_tefekkur/features/profile/ios_accounts.dart';
import 'package:ilahi_tefekkur/l10n/language.dart';

class _Session implements IosAccountService {
  final events = <String>[];
  @override
  bool current = true;
  bool registered = false;
  bool unavailable = false;
  bool failedSend = false;
  String? authFailure;
  bool pendingLogin = false;
  @override
  void close() => current = false;
  @override
  Future<bool> authenticate(String identifier, String password,
      {required bool register}) async {
    events.add(identifier);
    registered = register;
    if (authFailure case final code?) {
      throw FirebaseAuthException(code: code, message: 'private provider details');
    }
    return !register && !pendingLogin;
  }

  @override
  Future<void> sendCode(String locale) async {
    events.add('send $locale');
    if (failedSend) throw const HuzurApiException('test', statusCode: 503);
  }

  @override
  Future<void> verify(String code) async {
    events.add('verify');
    if (code != '001234') {
      throw const HuzurApiException('test', statusCode: 400);
    }
  }

  @override
  Future<void> claim(String handle) async {
    events.add('claim $handle');
    if (unavailable) throw const HuzurApiException('test', statusCode: 409);
  }

  @override
  Future<void> reset(String email, String locale) async {
    events.add('reset $locale $email');
  }
}

Future<_Session> _open(WidgetTester tester, {bool pending = false}) async {
  final session = _Session();
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = const Size(320, 690);
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(MaterialApp(
    locale: const Locale('tr'),
    supportedLocales: AppLocalizations.supportedLocales,
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    home: Scaffold(
        body: Center(
            child: AccountAccess(
      enabled: true,
      pending: pending,
      probe: () async => true,
      createService: () => session,
    ))),
  ));
  await tap(tester, find.byType(OutlinedButton));
  return session;
}

Future<void> tap(WidgetTester tester, Finder button) async {
  await tester.ensureVisible(button);
  await tester.tap(button);
  await tester.pumpAndSettle();
}

Future<void> submit(WidgetTester tester) =>
    tap(tester, find.byType(FilledButton));

Future<void> register(WidgetTester tester) async {
  await tap(tester, find.text(appText.iosNew));
  final fields = find.byType(TextField);
  await tester.enterText(fields.first, 'reader@example.com');
  await tester.enterText(fields.at(1), 'Reader_4');
  await tester.enterText(fields.last, 'fixture');
  await submit(tester);
}

void main() {
  test('digits retain leading zero across script and pasted separators', () {
    for (final input in ['001234', '٠٠١ ٢٣٤', '۰۰۱-۲۳۴', '００１２３４']) {
      expect(activationDigits(input), '001234');
    }
  });

  for (final lang in ['tr','en','ar']) {
    testWidgets('205 unavailable on old VDS, no email input in $lang', (t) async {
      await t.binding.setSurfaceSize(const Size(320, 580));
      addTearDown(() => t.binding.setSurfaceSize(null));
      int calls = 0;
      await t.pumpWidget(MaterialApp(
        locale: Locale(lang),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        home: Scaffold(body: Center(child: AccountAccess(enabled:true,
            probe: () async { calls++; return false; })))));
      final button = find.byType(OutlinedButton);
      await t.tap(button);
      await t.pumpAndSettle();
      expect(calls,1);
      expect(find.byType(SnackBar), findsOneWidget);
      expect(find.byType(TextField), findsNothing);
      expect(t.takeException(),isNull);
    });
  }
  testWidgets('activation accepts Arabic auto-fill and preserves zeroes', (t) async {
    final session = await _open(t, pending: true);
    await t.enterText(find.byType(TextField),'٠٠١ ٢٣٤');
    expect(t.widget<TextField>(find.byType(TextField)).controller!.text,'001234');
    await submit(t);
    expect(session.events,['verify']);
  });

  testWidgets(
      'code before claim, accepts leading zeros, handles wrong or short code',
      (tester) async {
    final session = await _open(tester);
    await register(tester);
    expect(session.registered, isTrue);
    expect(session.events, ['reader@example.com', 'send tr']);
    final input = find.byType(TextField);
    expect(input, findsOneWidget);
    expect(tester.widget<TextField>(input).autofillHints,
        contains(AutofillHints.oneTimeCode));
    expect(find.textContaining('huzurappsupport@gmail.com'), findsOneWidget);
    await tester.enterText(input, '12ab');
    await submit(tester);
    expect(find.text(appText.iosCodeLength), findsOneWidget);
    expect(session.events, hasLength(2));
    await tester.enterText(input, '111111');
    await submit(tester);
    expect(find.text(appText.iosInvalidCode), findsOneWidget);
    expect(session.events.last, 'verify');
    expect(find.text(appText.iosResend), findsNothing);
    await tester.pump(const Duration(seconds: 61));
    await tap(tester, find.text(appText.iosResend));
    expect(session.events.last, 'send tr');
    expect(tester.widget<TextField>(input).controller!.text, isEmpty);
    await tester.enterText(input, '001234');
    await submit(tester);
    expect(session.events, [
      'reader@example.com',
      'send tr',
      'verify',
      'send tr',
      'verify',
      'claim reader_4'
    ]);
    expect(session.current, isFalse);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'failed mail can be retried and taken name can be changed without a second signup',
      (tester) async {
    final session = await _open(tester);
    session.failedSend = true;
    await register(tester);
    expect(find.text(appText.iosMailService), findsOneWidget);
    expect(find.text(appText.iosBadLogin), findsNothing);
    session.failedSend = false;
    await tap(tester, find.text(appText.iosResend));
    session.unavailable = true;
    await tester.enterText(find.byType(TextField), '001234');
    await submit(tester);
    expect(find.text(appText.iosUnavailable), findsOneWidget);
    session.unavailable = false;
    await tester.enterText(find.byType(TextField), 'reader_5');
    await submit(tester);
    expect(session.events, [
      'reader@example.com',
      'send tr',
      'send tr',
      'verify',
      'claim reader_4',
      'claim reader_5'
    ]);
  });

  testWidgets(
      'resumed registration requires a verified code before choosing the handle',
      (tester) async {
    final session = await _open(tester, pending: true);
    await tester.enterText(find.byType(TextField), '001234');
    await submit(tester);
    expect(session.events, ['verify']);
    await tester.enterText(find.byType(TextField), 'Seher');
    await submit(tester);
    expect(session.events.last, 'claim seher');
  });

  testWidgets(
      'forgot password requests a link by email and displays the searchable sender',
      (tester) async {
    final session = await _open(tester);
    await tester.enterText(find.byType(TextField).first, 'reader_4');
    await tap(tester, find.text(appText.iosForgot));
    final field = find.byType(TextField);
    expect(tester.widget<TextField>(field).controller!.text, isEmpty);
    expect(find.textContaining('huzurappsupport@gmail.com'), findsOneWidget);
    await tester.enterText(field, 'not-an-address');
    await submit(tester);
    expect(find.text(appText.iosInvalidMail), findsOneWidget);
    expect(session.events, isEmpty);
    await tester.enterText(field, 'reader@example.com');
    await submit(tester);
    expect(session.events, ['reset tr reader@example.com']);
    expect(find.text(appText.iosResetDone), findsOneWidget);
    expect(find.textContaining('huzurappsupport@gmail.com'), findsOneWidget);
    expect(find.byType(TextField), findsNWidgets(2));
  });

  testWidgets('registration and login recover without exposing account state',
      (tester) async {
    final session = await _open(tester);
    session.authFailure = 'email-already-in-use';
    await register(tester);
    expect(find.text(appText.iosRegistered), findsOneWidget);
    expect(find.textContaining('private provider details'), findsNothing);
    expect(session.events, ['reader@example.com']);
    expect(find.text(appText.iosForgot), findsOneWidget);
    await tap(tester, find.text(appText.iosLogin));
    final fields = find.byType(TextField);
    expect(tester.widget<TextField>(fields.first).controller!.text,
        'reader@example.com');
    expect(tester.widget<TextField>(fields.last).controller!.text, isEmpty);
    session.authFailure = null;
    session.pendingLogin = true;
    await tester.enterText(fields.last, 'fixture');
    await submit(tester);
    expect(session.registered, isFalse);
    expect(session.events, ['reader@example.com', 'reader@example.com', 'send tr']);
    expect(find.text(appText.iosCheck), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('recovery from sign-up requires an explicit reset request',
      (tester) async {
    final session = await _open(tester);
    session.authFailure = 'email-already-in-use';
    await register(tester);
    await tap(tester, find.text(appText.iosForgot));
    expect(session.events, ['reader@example.com']);
    expect(tester.widget<TextField>(find.byType(TextField)).controller!.text,
        'reader@example.com');
    await submit(tester);
    expect(session.events, ['reader@example.com', 'reset tr reader@example.com']);
    expect(find.text(appText.iosResetDone), findsOneWidget);
  });

  testWidgets('provider faults do not look like an existing account or send mail',
      (tester) async {
    final session = await _open(tester);
    final errors = {
      'internal-error': appText.iosTryLater,
      'app-not-authorized': appText.iosAccountsPaused,
      'operation-not-allowed': appText.iosAccountsPaused,
      'admin-restricted-operation': appText.iosAccountsPaused,
      'too-many-requests': appText.iosTooMany,
      'network-request-failed': appText.connectionFailedCheckYourInternetConnection,
    };
    for (final entry in errors.entries) {
      session.authFailure = entry.key;
      if (session.events.isEmpty) {
        await register(tester);
      } else {
        await submit(tester);
      }
      expect(find.text(entry.value), findsOneWidget, reason: entry.key);
      expect(find.textContaining('private provider details'), findsNothing);
      expect(find.byType(LinearProgressIndicator), findsNothing);
    }
    expect(session.events, everyElement('reader@example.com'));
  });

  for (final identifier in ['Reader_4', 'reader@example.com']) {
    testWidgets('verified login with $identifier does not send a new email',
        (tester) async {
      final session = await _open(tester);
      await tester.enterText(find.byType(TextField).first, identifier);
      await tester.enterText(find.byType(TextField).last, 'fixture');
      await submit(tester);
      expect(session.events, [identifier.toLowerCase()]);
      expect(session.current, isFalse);
    });
  }
  test('all account emails use the same sender in every supported language',
      () {
    for (final locale in AppLocalizations.supportedLocales) {
      final t = lookupAppLocalizations(locale);
      for (final message in [t.iosResetHint, t.iosResetDone, t.iosVerifyNote]) {
        expect(message, contains('huzurappsupport@gmail.com'));
      }
    }
  });
}
