import 'dart:async';
import 'dart:convert';

import 'package:firebase_ai/firebase_ai.dart';
import 'package:firebase_app_check/firebase_app_check.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:ilahi_tefekkur/features/ai_huzur/assistant_service.dart';

class _Check extends Fake implements FirebaseAppCheck {
  int issued = 0;
  @override
  Future<String> getLimitedUseToken() async => 'check-${++issued}';
}

class _User extends Fake implements User {
  @override
  Future<String?> getIdToken([bool forceRefresh = false]) async => 'test-id';
}

class _Auth extends Fake implements FirebaseAuth {
  @override
  User get currentUser => _User();
}

class _App extends Fake implements FirebaseApp {
  final bool signedIn;
  _App(this.signedIn);
  final check = _Check();
  @override
  late final String name = 'app-${identityHashCode(this)}';
  @override
  bool get isAutomaticDataCollectionEnabled => true;
  @override
  FirebaseOptions get options => const FirebaseOptions(
      apiKey: 'public-test-key',
      projectId: 'test-project',
      appId: 'test-app',
      messagingSenderId: '123');
  @override
  T? getService<T extends FirebaseService>() {
    if (T == FirebaseAppCheck) return check as T;
    if (T == FirebaseAuth && signedIn) return _Auth() as T;
    return null;
  }
}

class _Service extends AssistantService {
  final String? owner;
  _Service(this.owner) : super(app: _App(owner != null));
  int refreshes = 0;
  @override
  Future<void> prepare(String? uid, {bool refresh = false}) async {
    if (refresh) refreshes++;
  }

  @override
  bool current(String? uid) => owner == uid;
  Future<String> ask(MockClientHandler reply) => http.runWithClient(
      () => generate(owner, 'system', const [TextPart('Namaz nasıl kılınır?')],
          active: () => true),
      () => MockClient(reply));
}

http.Response _answer(String reason, String text) => http.Response.bytes(
    utf8.encode(jsonEncode({
      'candidates': [
        {
          'finishReason': reason,
          'content': {
            'role': 'model',
            'parts': [
              {'thought': true, 'text': 'private'},
              {'text': text}
            ]
          }
        }
      ]
    })),
    200,
    headers: {'content-type': 'application/json'});

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('Ad preflight checks the configured model with no user content',
      () async {
    final service = _Service('signed-in');
    late http.Request probe;
    await http.runWithClient(
        () => service.checkModel('signed-in', active: () => true),
        () => MockClient((r) async {
              probe = r;
              return http.Response('{"totalTokens":2}', 200);
            }));
    expect(
        probe.url.path, endsWith('/${AssistantService.modelName}:countTokens'));
    expect(probe.headers['X-Firebase-AppCheck'], 'check-1');
    expect(probe.headers['Authorization'], 'Firebase test-id');
    expect(probe.body, contains('Huzur'));
    expect(probe.body, isNot(contains('systemInstruction')));
  });
  for (final owner in ['signed-in']) {
    test('AI SDK uses Firebase proxy, App Check and correct auth for $owner',
        () async {
      final service = _Service(owner);
      final requests = <http.Request>[];
      final output = await service.ask((request) async {
        requests.add(request);
        if (requests.length == 1) {
          return http.Response(
              '{"error":{"code":401,"message":"expired"}}', 401);
        }
        return _answer('STOP', 'Merhaba, سلام');
      });
      expect(output, 'Merhaba, سلام');
      expect(service.refreshes, 1);
      expect(requests, hasLength(2));
      for (final (i, request) in requests.indexed) {
        expect(request.url.toString(),
            'https://firebasevertexai.googleapis.com/v1beta/projects/test-project/models/${AssistantService.modelName}:generateContent');
        expect(request.headers['X-Firebase-AppCheck'], 'check-${i + 1}');
        expect(request.headers['Authorization'],
            'Firebase test-id');
        expect(request.headers['x-goog-api-key'], 'public-test-key');
        expect(
            utf8.decode(request.bodyBytes), contains('Namaz nasıl kılınır?'));
      }
    });
  }
  test(
      'No credit for incomplete, empty, thought-only, filtered or malformed replies',
      () async {
    for (final response in [
      _answer('MAX_TOKENS', 'partial'),
      _answer('STOP', ' '),
      _answer('SAFETY', 'partial'),
      http.Response('{"candidates":[]}', 200),
      http.Response('<html>', 200),
      http.Response('{"candidates":[', 200),
    ]) {
      await expectLater(_Service('signed-in').ask((_) async => response),
          throwsA(AssistantFailure.invalid));
    }
  });
  test('A timeout or 429 never generates another request', () async {
    final service = _Service('signed-in');
    int calls = 0;
    await expectLater(service.ask((_) async {
      calls++;
      throw TimeoutException('lost');
    }), throwsA(AssistantFailure.timeout));
    await expectLater(service.ask((_) async {
      calls++;
      return http.Response('busy', 429);
    }), throwsA(AssistantFailure.busy));
    expect(calls, 2);
  });
  test('Guest requests fail before reaching the AI SDK', () async {
    final guest = _Service(null);
    await expectLater(guest.ask((_) async => throw StateError('network called')),
        throwsA(AssistantFailure.session));
  });
  test('No silent fallback to a different user or disabled model', () async {
    final service = _Service('a');
    await expectLater(service.generate('b', 's', [], active: () => true),
        throwsA(AssistantFailure.session));
    await expectLater(service.ask((_) async => http.Response('missing', 404)),
        throwsA(AssistantFailure.configuration));
    expect(AssistantFailure.from(InvalidApiKey('redacted')),
        AssistantFailure.configuration);
  });
}
