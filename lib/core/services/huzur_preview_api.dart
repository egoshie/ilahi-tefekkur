import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

/// Transport for the new independent API. Not wired into production screens.
/// Credentials remain in memory until the native Keychain integration lands.
class HuzurPreviewException implements Exception {
  const HuzurPreviewException(this.code, {this.statusCode});

  final String code;
  final int? statusCode;

  @override
  String toString() => 'HuzurPreviewException($code, $statusCode)';
}

class HuzurPreviewApi {
  HuzurPreviewApi({
    required Uri baseUri,
    required http.Client client,
    DateTime Function()? now,
  })  : _base = baseUri,
        _client = client,
        _now = now ?? DateTime.now {
    if (_base.scheme != 'https' ||
        _base.host.isEmpty ||
        _base.userInfo.isNotEmpty ||
        _base.hasQuery ||
        _base.hasFragment ||
        (_base.path.isNotEmpty && _base.path != '/')) {
      throw ArgumentError('An HTTPS origin is required');
    }
  }

  final Uri _base;
  final http.Client _client;
  final DateTime Function() _now;
  String? _token;
  DateTime? _expiresAt;
  int _generation = 0;

  bool get signedIn =>
      _token != null && (_expiresAt?.isAfter(_now()) ?? false);

  void clearSession() {
    _generation++;
    _token = null;
    _expiresAt = null;
  }

  Future<Map<String, dynamic>> _request(
    String method,
    String path, {
    Map<String, dynamic>? body,
    bool authenticated = false,
  }) async {
    if (authenticated && !signedIn) {
      clearSession();
      throw const HuzurPreviewException('authentication_required');
    }
    final generation = _generation;
    final request = http.Request(method, _base.resolve(path))
      ..followRedirects = false
      ..headers['Accept'] = 'application/json';
    if (authenticated) {
      request.headers['Authorization'] = 'Bearer $_token';
    }
    if (body != null) {
      request.headers['Content-Type'] = 'application/json';
      request.body = jsonEncode(body);
    }
    try {
      final response = await _client.send(request).timeout(
            const Duration(seconds: 40),
          );
      final bytes = <int>[];
      await for (final chunk
          in response.stream.timeout(const Duration(seconds: 15))) {
        bytes.addAll(chunk);
        if (bytes.length > 256 * 1024) {
          throw const HuzurPreviewException('response_too_large');
        }
      }
      if (authenticated && generation != _generation) {
        throw const HuzurPreviewException('session_changed');
      }
      if (response.statusCode == 401 && authenticated) {
        clearSession();
      }
      if (response.statusCode < 200 || response.statusCode >= 300) {
        throw HuzurPreviewException(
          'request_rejected',
          statusCode: response.statusCode,
        );
      }
      final decoded = jsonDecode(utf8.decode(bytes));
      if (decoded is! Map<String, dynamic>) {
        throw const HuzurPreviewException('invalid_response');
      }
      return decoded;
    } on TimeoutException {
      throw const HuzurPreviewException('timeout');
    } on FormatException {
      throw const HuzurPreviewException('invalid_response');
    } on http.ClientException {
      throw const HuzurPreviewException('connection_failed');
    }
  }

  Future<String> challenge() async {
    final data = await _request('POST', '/v1/auth/challenge', body: {});
    final nonce = data['nonce'];
    if (nonce is! String || !RegExp(r'^[A-Za-z0-9_-]{43}$').hasMatch(nonce)) {
      throw const HuzurPreviewException('invalid_challenge');
    }
    return nonce;
  }

  Future<void> signIn({
    required String nonce,
    required String identityToken,
  }) async {
    clearSession();
    final generation = _generation;
    final data = await _request('POST', '/v1/auth/apple', body: {
      'nonce': nonce,
      'identityToken': identityToken,
    });
    final token = data['token'];
    final expiry = data['expiresAt'];
    if (token is! String ||
        !RegExp(r'^[A-Za-z0-9_-]{43}$').hasMatch(token) ||
        expiry is! int ||
        expiry <= _now().millisecondsSinceEpoch ||
        expiry > _now().millisecondsSinceEpoch + 24 * 60 * 60 * 1000) {
      throw const HuzurPreviewException('invalid_session');
    }
    if (generation != _generation) {
      throw const HuzurPreviewException('session_changed');
    }
    _token = token;
    _expiresAt = DateTime.fromMillisecondsSinceEpoch(expiry);
  }

  Future<Map<String, dynamic>> me() =>
      _request('GET', '/v1/me', authenticated: true);

  Future<Map<String, dynamic>> quota() =>
      _request('GET', '/v1/ai/quota', authenticated: true);

  /// The caller must obtain explicit user consent before calling this method.
  Future<Map<String, dynamic>> ask({
    required String requestId,
    required String question,
    required String consentVersion,
  }) {
    if (consentVersion != 'huzur-ai-preview-v1') {
      throw const HuzurPreviewException('consent_required');
    }
    if (question.trim().isEmpty || question.length > 4000) {
      throw const HuzurPreviewException('invalid_question');
    }
    return _request('POST', '/v1/ai/ask', authenticated: true, body: {
      'requestId': requestId,
      'question': question,
      'consentVersion': consentVersion,
    });
  }

  Future<void> signOut() async {
    final generation = _generation;
    try {
      if (signedIn) {
        await _request('POST', '/v1/auth/logout',
            authenticated: true, body: {});
      }
    } finally {
      if (generation == _generation) clearSession();
    }
  }
}
