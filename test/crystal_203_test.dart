import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:ilahi_tefekkur/core/services/dua_submission.dart';
import 'package:ilahi_tefekkur/core/services/huzur_api_service.dart';
import 'package:ilahi_tefekkur/features/profile/profile_screen.dart';
import 'package:ilahi_tefekkur/l10n/language.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Transport extends HuzurApiService {
  _Transport(http.Client client)
      : super(client: client, baseUrl: 'https://unit.invalid');
  String owner = 'first';
  @override
  Future<Map<String, String>> postingHeaders(String uid) async {
    if (owner != uid) throw const HuzurApiException('Session', statusCode: 401);
    return {};
  }

  String? receipt;
  @override
  Future<Map<String, dynamic>> submissionStatus(
      String owner, String operation) async {
    receipt = operation;
    return _success;
  }
}

const _success = {
  'created': true,
  'post': {'id': '82cdd0c9-e560-41df-8b80-4ef397c26dac'}
};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));
  for (final masked in [false, true]) {
    test('One POST and no Apple verification for masked=$masked', () async {
      final calls = <http.Request>[];
      final api = _Transport(MockClient((r) async {
        calls.add(r);
        return http.Response(jsonEncode(_success), 201);
      }));
      addTearDown(api.close);
      final proof = masked ? 'f' * 64 : null;
      await DuaSubmission('first').send(api, 'Test message', 'TR',
          current: () => true,creditId: '6674cf39-b386-4efd-abaf-0095a15b150f', authorPreview: proof);
      expect(calls.single.method, 'POST');
      expect(calls.single.headers['X-Huzur-Share-Credit'],'6674cf39-b386-4efd-abaf-0095a15b150f');
      expect(calls.single.url.path, '/v1/dua/sharing/posts');
      expect(calls.single.headers['X-Huzur-Author-Preview'], proof);
      expect(calls.single.headers['Idempotency-Key'], isNotEmpty);
      expect(jsonDecode(calls.single.body),
          {'body': 'Test message', 'country_code': 'TR'});
      expect(await DuaSubmission('first').read(), isNull);
    });
  }
  test('Concurrent taps, interrupted response, restoration and changed account',
      () async {
    final reply = Completer<http.Response>();
    final calls = <http.Request>[];
    final api = _Transport(MockClient((r) {
      calls.add(r);
      return reply.future;
    }));
    addTearDown(api.close);
    final draft = DuaSubmission('first');
    Future<void> send() =>
        draft.send(api, 'Test message', 'TR', current: () => true);
    final pending = send();
    await expectLater(
        send(),
        throwsA(isA<HuzurApiException>()
            .having((e) => e.apiCode, 'busy', 'pending')));
    reply.complete(http.Response('', 503));
    await expectLater(pending, throwsA(same(DuaSubmission.uncertain)));
    expect((await draft.read())?['body'], 'Test message');
    expect(await DuaSubmission('other').read(), isNull);
    await send();
    expect(api.receipt, calls.single.headers['Idempotency-Key']);
    api.owner = 'other';
    await expectLater(
        send(),
        throwsA(isA<HuzurApiException>()
            .having((e) => e.statusCode, 'session', 401)));
    expect(calls, hasLength(1));
  });
  for (final code in [
    'purchase_account_mismatch',
    'legacy_claim_requires_review',
    'purchase_already_bound',
    'submission_conflict',
    'apple_environment_mismatch',
    'unknown_conflict'
  ]) {
    test('Classify by reason $code, not status alone', () async {
      final api = _Transport(MockClient(
          (r) async => http.Response(jsonEncode({'detail': code}), 409)));
      addTearDown(api.close);
      await expectLater(
          DuaSubmission('first')
              .send(api, 'Test message', 'TR', current: () => true),
          throwsA(isA<HuzurApiException>()
              .having((e) => e.apiCode, 'reason', code)
              .having((e) => e.isOwnershipIssue, 'link',
                  code.startsWith('purchase') || code.startsWith('legacy'))));
    });
  }
  for (final locale in ['tr', 'en', 'ar']) {
    testWidgets('Copy reference only, no keyboard $locale', (tester) async {
      const ref = 'support-reference';
      String? copied;
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method == 'Clipboard.setData') copied = call.arguments['text'];
        return null;
      });
      addTearDown(() =>
          messenger.setMockMethodCallHandler(SystemChannels.platform, null));
      await tester.pumpWidget(MaterialApp(
          locale: Locale(locale),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: const Scaffold(body: PurchaseSupportDialog(reference: ref))));
      await tester.pumpAndSettle();
      expect(find.textContaining(r'\n\n'), findsNothing);
      expect(find.text(ref), findsOneWidget);
      await tester.tap(find.byIcon(Icons.copy_rounded));
      await tester.pumpAndSettle();
      expect(copied, ref);
      expect(tester.testTextInput.isVisible, isFalse);
    });
  }
}
