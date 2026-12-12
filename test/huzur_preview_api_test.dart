import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:ilahi_tefekkur/core/services/huzur_preview_api.dart';

void main() {
  final now = DateTime.utc(2026, 12, 12);
  final token = List.filled(43, 'a').join();
  final nonce = List.filled(43, 'b').join();

  test('rejects insecure or credential-bearing API origins', () {
    final client = MockClient((_) async => http.Response('{}', 200));
    for (final url in [
      'http://example.com',
      'https://user@example.com',
      'https://example.com/path',
    ]) {
      expect(
        () => HuzurPreviewApi(baseUri: Uri.parse(url), client: client),
        throwsArgumentError,
      );
    }
    client.close();
  });

  test('challenge, login, authenticated quota and logout', () async {
    final client = MockClient((request) async {
      final path = request.url.path;
      if (path == '/v1/auth/challenge') {
        return http.Response(jsonEncode({'nonce': nonce}), 201);
      }
      if (path == '/v1/auth/apple') {
        expect(jsonDecode(request.body)['nonce'], nonce);
        return http.Response(
          jsonEncode({
            'token': token,
            'expiresAt': now.millisecondsSinceEpoch + 3600000,
          }),
          200,
        );
      }
      expect(request.headers['authorization'], 'Bearer $token');
      return http.Response(
          jsonEncode({'available': 3, 'success': true}), 200);
    });
    addTearDown(client.close);
    final api = HuzurPreviewApi(
      baseUri: Uri.parse('https://example.com'),
      client: client,
      now: () => now,
    );
    expect(await api.challenge(), nonce);
    await api.signIn(nonce: nonce, identityToken: 'test');
    expect(api.signedIn, isTrue);
    expect((await api.quota())['available'], 3);
    await api.signOut();
    expect(api.signedIn, isFalse);
  });

  test('unauthorized response clears the local session', () async {
    final client = MockClient((request) async {
      if (request.url.path == '/v1/auth/apple') {
        return http.Response(
          jsonEncode({
            'token': token,
            'expiresAt': now.millisecondsSinceEpoch + 3600000,
          }),
          200,
        );
      }
      return http.Response('{}', 401);
    });
    addTearDown(client.close);
    final api = HuzurPreviewApi(
      baseUri: Uri.parse('https://example.com'),
      client: client,
      now: () => now,
    );
    await api.signIn(nonce: nonce, identityToken: 'test');
    await expectLater(api.quota(), throwsA(isA<HuzurPreviewException>()));
    expect(api.signedIn, isFalse);
  });

  test('AI consent checked before network request', () {
    final client = MockClient((_) async => throw StateError('unexpected'));
    addTearDown(client.close);
    final api = HuzurPreviewApi(
      baseUri: Uri.parse('https://example.com'),
      client: client,
    );
    expect(
      () => api.ask(
        requestId: 'test-request-1234',
        question: 'Dua nedir?',
        consentVersion: 'invalid',
      ),
      throwsA(isA<HuzurPreviewException>()),
    );
  });
}
