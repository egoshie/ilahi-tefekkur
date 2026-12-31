import 'dart:async';
import 'dart:convert';
import 'dart:math';
import 'package:shared_preferences/shared_preferences.dart';
import 'huzur_api_service.dart';

/// The write-ahead record survives route changes and process death. Never retry
/// a post on a 404/timeout from a server without receipt support.
class DuaSubmission {
  final String uid;
  DuaSubmission(this.uid);
  static final _sending = <String>{};
  static final _uuid = RegExp(r'^[0-9a-f]{8}-(?:[0-9a-f]{4}-){3}[0-9a-f]{12}$',
      caseSensitive: false);
  static String newOperationId() {
    final random = Random.secure();
    final bytes = List.generate(16, (_) => random.nextInt(256));
    bytes[6] = bytes[6] & 15 | 64;
    bytes[8] = bytes[8] & 63 | 128;
    final hex = bytes.map((n) => n.toRadixString(16).padLeft(2, '0')).join();
    return [
      hex.substring(0, 8),
      hex.substring(8, 12),
      hex.substring(12, 16),
      hex.substring(16, 20),
      hex.substring(20)
    ].join('-');
  }

  String get _key =>
      'huzur.dua.intent.v1.${base64Url.encode(utf8.encode(uid))}';
  static bool acknowledged(Map<String, dynamic> response) {
    final post = response['post'];
    return response['created'] == true &&
        post is Map &&
        post['id'] is String &&
        _uuid.hasMatch(post['id']) &&
        post['id'] != '00000000-0000-0000-0000-000000000000';
  }

  Future<SharedPreferences> get _prefs =>
      SharedPreferences.getInstance().timeout(const Duration(seconds: 5));
  Future<Map?> read() async {
    final saved = (await _prefs).getString(_key);
    if (saved == null) return null;
    final row = jsonDecode(saved) as Map;
    if (row['body'] is! String ||
        row['country'] is! String ||
        !_uuid.hasMatch(row['id'] as String)) {
      throw const FormatException();
    }
    return row;
  }

  Future<void> clear() async {
    final p = await _prefs;
    if (!await p.remove(_key)) {
      await p.reload();
      throw StateError('draft storage');
    }
  }

  // The same per-user record doubles as an editable draft, but a pending
  // receipt always wins over text edits, including late sheet disposal.
  Future<void> saveDraft(String body, String country) async {
    final prefs = await _prefs;
    final prior = await read();
    if (_sending.contains(uid) || (prior != null && prior['rejected'] != true)) {
      return;
    }
    if (body.trim().isEmpty) {
      await clear();
      return;
    }
    if (!await prefs.setString(
        _key,
        jsonEncode({
          'body': body,
          'country': country,
          'id': newOperationId(),
          'rejected': true
        }))) {
      throw StateError('draft storage');
    }
  }

  static const uncertain =
      HuzurApiException('receipt', apiCode: 'result_unknown');

  Future<void> send(HuzurApiService api, String body, String country,
      {String? authorPreview,
      String? creditId,
      required bool Function() current}) async {
    if (!_sending.add(uid)) {
      throw const HuzurApiException('busy', apiCode: 'pending');
    }
    void check() {
      if (!current()) throw const HuzurApiException('session', statusCode: 401);
    }

    try {
      final saved = await read();
      final pending = saved?['rejected'] == true ? null : saved;
      check();
      final id = pending?['id'] as String? ?? newOperationId();
      if (pending != null) {
        if (body != pending['body']) throw uncertain;
        country = pending['country'];
        creditId = pending['credit'] as String?;
        // Never upgrade a previous anonymous submission on recovery.
        authorPreview = pending['authorPreview'] as String?;
        final Map<String, dynamic> prior;
        try {
          prior = await api.submissionStatus(uid, id);
        } catch (_) {
          throw uncertain;
        }
        check();
        if (acknowledged(prior)) {
          await clear();
          return;
        }
        if (prior['created'] != false || prior['idempotency'] != 'v1') {
          throw uncertain;
        }
      }
      final prefs = await _prefs;
      check();
      if (!await prefs.setString(
          _key,
          jsonEncode({
            'body': body,
            'country': country,
            'id': id,
            if (creditId != null) 'credit': creditId,
            if (authorPreview != null) 'authorPreview': authorPreview
          }))) {
        await prefs.reload();
        throw StateError('draft storage');
      }
      check();
      try {
        final result = await api.createDuaPost(
            body: body,
            countryCode: country,
            expectedUid: uid,
            authorPreview: authorPreview,
            creditId: creditId,
            operationId: id);
        if (!acknowledged(result)) throw uncertain;
        await clear();
      } on HuzurApiException catch (e) {
        if (e.statusCode == 408 || (e.statusCode ?? 0) >= 500) throw uncertain;
        if (e.apiCode == 'result_unknown' ||
            e.apiCode == 'submission_conflict') {
          rethrow;
        }
        // A refusal before publication or a definite validation rejection.
        // A refused request may be edited even after a route change.
        // Keep the text, but never reuse the ID for an edited submission.
        if (current()) {
          if (!await prefs.setString(
              _key,
              jsonEncode({
                'body': body,
                'country': country,
                'id': id,
                'rejected': true
              }))) {
            await prefs.reload();
          }
        }
        rethrow;
      } catch (_) {
        throw uncertain;
      }
    } finally {
      _sending.remove(uid);
    }
  }
}
