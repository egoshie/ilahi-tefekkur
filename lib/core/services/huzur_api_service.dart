import "dart:async";
import "dart:convert";
import "dart:io";

import 'package:flutter/foundation.dart'
    show protected, defaultTargetPlatform, TargetPlatform;
import "package:http/http.dart" as http;

import 'package:crypto/crypto.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'app_startup_service.dart';
import 'dua_submission.dart';
import 'pricing_and_premium_service.dart';

class HuzurApiException implements Exception {
  const HuzurApiException(
    this.message, {
    this.statusCode,
    this.apiCode,
    this.serverDetail,
  });

  final String message;
  final int? statusCode;
  final String? apiCode;
  final String? serverDetail;

  bool get isOwnershipIssue => const {
        'purchase_account_mismatch',
        'purchase_already_bound',
        'legacy_claim_requires_review',
        'purchase_account_or_environment_mismatch',
        'community_link_required',
      }.contains(apiCode);

  @override
  String toString() =>
      "HuzurApiException: $message (HTTP $statusCode, $apiCode)";
}

enum DuaAdsBlocked { paused, unavailable }

class HuzurApiService {
  HuzurApiService({
    http.Client? client,
    String? baseUrl,
  })  : _client = client ?? http.Client(),
        _baseUrl =
            (baseUrl ?? const String.fromEnvironment("HUZUR_API_BASE_URL"))
                .trim();

  final http.Client _client;
  final String _baseUrl;

  Uri _validatedBaseUri() {
    if (_baseUrl.isEmpty) {
      throw StateError("HUZUR_API_BASE_URL henüz yapılandırılmadı.");
    }

    final uri = Uri.tryParse(_baseUrl);
    if (uri == null || uri.scheme != "https" || uri.host.isEmpty) {
      throw StateError("Huzur API adresi geçerli bir HTTPS adresi olmalı.");
    }
    return uri;
  }

  Future<Map<String, dynamic>> iosCampaignRequest(String? uid,
      {String? poll, List<int>? choices}) async {
    final epoch = AppStartupService.epoch;
    bool current() => AppStartupService.currentUid == uid && AppStartupService.epoch == epoch;
    if (!current()) throw StateError('Session changed');
    final headers = uid != null ? await _accountHeaders(expectedUid: uid) :
      {'X-Firebase-AppCheck': await AppStartupService.attestation.getToken() ?? ''};
    if (!current() || (headers['X-Firebase-AppCheck'] ?? '').isEmpty) {
      throw StateError('Missing credentials');
    }
    if (poll != null && (uid == null || !RegExp(r'^[0-9a-f-]{36}$').hasMatch(poll))) {
      throw StateError('Invalid vote');
    }
    final path = poll == null ? 'active' : '$poll/vote';
    final req = http.Request(poll == null ? 'GET':'POST',
        _validatedBaseUri().resolve('/v1/ios/campaigns/$path'))
      ..followRedirects = false
      ..headers.addAll(headers);
    if (poll != null) {
      req.headers['Content-Type'] = 'application/json';
      req.body = jsonEncode({'choices':choices});
    }
    final response = await _client.send(req).timeout(const Duration(seconds: 8));
    final bytes = await response.stream.toBytes().timeout(const Duration(seconds: 6));
    if (!current() || response.statusCode != 200 || bytes.length > 131072) {
      throw HuzurApiException('Campaign unavailable',statusCode:response.statusCode);
    }
    return jsonDecode(utf8.decode(bytes)) as Map<String,dynamic>;
  }

  Future<Map<String, dynamic>> _publicGet(
    String path, {
    Map<String, String>? queryParameters,
  }) async {
    final uri = _validatedBaseUri().resolve(path);
    final requestUri = queryParameters == null
        ? uri
        : uri.replace(queryParameters: queryParameters);

    final response = await _client.get(
      requestUri,
      headers: {
        "Accept": "application/json",
        if (Platform.isAndroid && path == '/v1/dua/pins')
          'X-Huzur-Platform': 'android'
      },
    ).timeout(const Duration(seconds: 15));

    if (response.statusCode != 200) {
      throw HuzurApiException(
        "Dünya verileri alınamadı.",
        statusCode: response.statusCode,
      );
    }

    final decoded = jsonDecode(utf8.decode(response.bodyBytes));
    if (decoded is! Map<String, dynamic>) {
      throw const HuzurApiException("Sunucudan geçersiz yanıt alındı.");
    }
    return decoded;
  }

  Future<Map<String, dynamic>> getCountries() {
    return _publicGet("/v1/countries");
  }

  Future<Map<String, dynamic>> getWorldRanking({String? dayKey}) {
    return _publicGet(
      "/v1/world/ranking",
      queryParameters: dayKey == null ? null : {"day_key": dayKey},
    );
  }

  Future<void> updateMyCountry(String countryCode,
      {required String expectedUid}) async {
    final headers = await _accountHeaders(expectedUid: expectedUid);
    headers['Content-Type'] = 'application/json';
    final response = await _client
        .put(
          _validatedBaseUri().resolve("/v1/me/country"),
          headers: headers,
          body: jsonEncode({"country_code": countryCode}),
        )
        .timeout(const Duration(seconds: 15));

    if (response.statusCode != 200) {
      throw HuzurApiException(
        "Ülke tercihi sunucuya kaydedilemedi.",
        statusCode: response.statusCode,
      );
    }
  }

  Future<Map<String, dynamic>> getCurrentUser() async {
    final uid = AppStartupService.currentUid;
    if (uid == null) {
      throw const HuzurApiException('Oturum gerekli.', statusCode: 401);
    }
    final headers = await _accountHeaders(expectedUid: uid);
    try {
      final response = await _client
          .get(
            _validatedBaseUri().resolve("/v1/me"),
            headers: headers,
          )
          .timeout(const Duration(seconds: 15));
      if (AppStartupService.currentUid != uid) {
        throw const HuzurApiException('Oturum değişti.', statusCode: 401);
      }
      if (response.statusCode != 200) {
        throw HuzurApiException(
          "Huzur sunucusu isteği kabul etmedi.",
          statusCode: response.statusCode,
        );
      }

      final decoded = jsonDecode(utf8.decode(response.bodyBytes));
      if (decoded is! Map<String, dynamic>) {
        throw const HuzurApiException("Sunucudan geçersiz yanıt alındı.");
      }

      return decoded;
    } on TimeoutException {
      throw const HuzurApiException("Huzur sunucusu zaman aşımına uğradı.");
    } on FormatException {
      throw const HuzurApiException("Sunucu yanıtı okunamadı.");
    }
  }

  Future<Map<String, dynamic>> syncDhikrBatch({
    required String expectedUid,
    required String requestId,
    required int count,
    required String countryCode,
    required String dayKey,
  }) async {
    final headers = await _accountHeaders(expectedUid: expectedUid);
    final response = await _client
        .post(
          _validatedBaseUri().resolve("/v1/dhikr/batches"),
          headers: {...headers, "Content-Type": "application/json"},
          body: jsonEncode({
            "request_id": requestId,
            "count": count,
            "country_code": countryCode,
            "day_key": dayKey,
          }),
        )
        .timeout(const Duration(seconds: 15));

    if (response.statusCode != 200) {
      throw HuzurApiException(
        "Zikir senkronizasyonu reddedildi.",
        statusCode: response.statusCode,
      );
    }

    final decoded = jsonDecode(utf8.decode(response.bodyBytes));
    if (decoded is! Map<String, dynamic>) {
      throw const HuzurApiException("Sunucu yanıtı okunamadı.");
    }

    return decoded;
  }

  Future<Map<String, String>> _accountHeaders(
      {String? expectedUid, bool fresh = false, bool activation = false}) async {
    if (AppStartupService.pendingVerification && !activation) {
      throw const HuzurApiException('Verification required', statusCode: 403);
    }
    final epoch = AppStartupService.epoch;
    final user = AppStartupService.auth.currentUser;
    if (user == null || (expectedUid != null && user.uid != expectedUid)) {
      throw const HuzurApiException(
        "Bu işlem için Huzur hesabına giriş yapmalısın.",
        statusCode: 401,
      );
    }

    final idToken =
        await user.getIdToken(fresh).timeout(const Duration(seconds: 7));
    final appCheckToken = await AppStartupService.attestation
        .getToken(fresh)
        .timeout(const Duration(seconds: 7));

    if (idToken == null ||
        idToken.isEmpty ||
        appCheckToken == null ||
        appCheckToken.isEmpty) {
      throw const HuzurApiException("Güvenlik tokenları alınamadı.");
    }

    if (AppStartupService.epoch != epoch || AppStartupService.auth.currentUser?.uid != user.uid) {
      throw const HuzurApiException('Oturum değişti.', statusCode: 401);
    }

    return {
      "Accept": "application/json",
      "Authorization": "Bearer $idToken",
      "X-Firebase-AppCheck": appCheckToken,
      if (Platform.isAndroid) "X-Huzur-Platform": "android",
    };
  }

  Future<Map<String, dynamic>> _duaAuthenticatedPost(
    String path, {
    Map<String, dynamic>? body,
    String? expectedUid,
    String? operationId,
    String? authorPreview,
    String? creditId,
  }) async {
    final headers = path.startsWith('$_share/')
        ? await postingHeaders(expectedUid!)
        : await _accountHeaders(expectedUid: expectedUid);
    // Protocol negotiation only. Neither a membership flag nor a grant.
    final share207 = defaultTargetPlatform == TargetPlatform.iOS &&
        path.startsWith('$_share/');
    if (share207) headers['X-Huzur-Share-Policy'] = 'ios207';
    if (authorPreview != null &&
        path == '$_share/posts' &&
        RegExp(r'^[0-9a-f]{64}$').hasMatch(authorPreview)) {
      headers['X-Huzur-Author-Preview'] = authorPreview;
    }
    if (creditId != null) headers["X-Huzur-Share-Credit"] = creditId;
    if (operationId != null) headers['Idempotency-Key'] = operationId;

    if (body != null) {
      headers["Content-Type"] = "application/json";
    }

    final response = await _client
        .post(
          _validatedBaseUri().resolve(path),
          headers: headers,
          body: body == null ? null : jsonEncode(body),
        )
        .timeout(const Duration(seconds: 15));

    if (response.statusCode < 200 || response.statusCode >= 300) {
      String? apiCode;
      String? serverDetail;
      try {
        final errorJson = jsonDecode(utf8.decode(response.bodyBytes));
        if (errorJson is Map<String, dynamic>) {
          apiCode = (errorJson['code'] ?? errorJson['error'])?.toString();
          serverDetail =
              (errorJson['detail'] ?? errorJson['message'])?.toString();
        }
      } catch (_) {
        // Non-JSON API errors are kept generic for the user.
      }
      if (operationId != null) {
        if (response.statusCode >= 500 || response.statusCode == 408) {
          throw DuaSubmission.uncertain;
        }
        final detail = errorCode(response);
        apiCode = detail ?? 'post_rejected';
        serverDetail = null;
      }
      throw HuzurApiException(
        "Dua işlemi tamamlanamadı.",
        statusCode: response.statusCode,
        apiCode: apiCode,
        serverDetail: serverDetail,
      );
    }

    final decoded = jsonDecode(utf8.decode(response.bodyBytes));
    if (decoded is! Map<String, dynamic>) {
      if (path == '$_share/posts') throw DuaSubmission.uncertain;
      throw const HuzurApiException("Sunucudan geçersiz yanıt alındı.");
    }
    if (share207 && path != '$_share/posts' && decoded['policy'] != 'ios207') {
      // A pre-207 server would incorrectly ask every member to watch an ad.
      throw const HuzurApiException('Sharing policy unavailable', apiCode:'policy_unavailable');
    }
    return decoded;
  }

  Future<Map<String, dynamic>> getDuaPins(String? uid) async {
    const path = '/v1/dua/pins';
    if (uid == null) return _publicGet(path);
    final headers = await _accountHeaders(expectedUid: uid);
    final response = await _client
        .get(_validatedBaseUri().resolve(path), headers: headers)
        .timeout(const Duration(seconds: 4));
    if (response.statusCode != 200 ||
        AppStartupService.auth.currentUser?.uid != uid) {
      throw StateError('Unavailable');
    }
    return jsonDecode(utf8.decode(response.bodyBytes)) as Map<String, dynamic>;
  }

  // The signed Unity callback, not the client, grants pin progress.
  Future<Map<String, dynamic>> beginDuaPin(String postId, String uid) =>
      _duaAuthenticatedPost(
        '/v1/dua/posts/${Uri.encodeComponent(postId)}/pin',
        expectedUid: uid,
      );

  Future<Map<String, dynamic>> duaPinStatus(String intent, String uid) =>
      _duaAuthenticatedPost(
        '/v1/dua/pins/${Uri.encodeComponent(intent)}/status',
        expectedUid: uid,
      );

  Future<Map<String, dynamic>> issueDuaPinAd(
          String intent, String uid, int step) =>
      _duaAuthenticatedPost(
        '/v1/dua/pins/${Uri.encodeComponent(intent)}/ad?step=$step&deferred=true',
        expectedUid: uid,
      );

  Future<void> pinPresentation(String intent, String uid, String sid, bool started) async {
    await _duaAuthenticatedPost('/v1/dua/pins/${Uri.encodeComponent(intent)}/presentation',
        expectedUid:uid,body:{'sid':sid,'started':started});
  }

  Future<Map<String, dynamic>> getDuaPosts({int limit = 30}) async {
    final user = AppStartupService.currentUid == null ? null : AppStartupService.auth.currentUser;
    // One authenticated request gives both panels the same viewer and block list.
    if (Platform.isIOS) {
      final epoch = AppStartupService.epoch;
      final uri = _validatedBaseUri().resolve('/v1/ios/community').replace(
          queryParameters: {'limit': limit.toString()});
      final headers = user == null
          ? <String, String>{'Accept': 'application/json'}
          : await _accountHeaders(expectedUid: user.uid);
      final response = await _client.get(uri, headers: headers)
          .timeout(const Duration(seconds: 12));
      if (epoch != AppStartupService.epoch || AppStartupService.currentUid != user?.uid) {
        throw const HuzurApiException('Session', statusCode: 401);
      }
      if (response.statusCode == 200) {
        final value = jsonDecode(utf8.decode(response.bodyBytes));
        if (value is! Map<String, dynamic> || !value.containsKey('pins')) {
          throw const FormatException('Feed');
        }
        return value;
      }
      // Only an older backend can fall back to separate, still authenticated reads.
      if (response.statusCode != 404) {
        throw HuzurApiException('Feed', statusCode: response.statusCode);
      }
    }
    if (user == null) {
      return _publicGet(
        "/v1/dua/posts",
        queryParameters: {"limit": limit.toString()},
      );
    }

    // Authenticated feed requests allow the server to apply this user's block list.
    final headers = await _accountHeaders();
    final uri = _validatedBaseUri()
        .resolve("/v1/dua/posts")
        .replace(queryParameters: {"limit": limit.toString()});
    final response = await _client
        .get(uri, headers: headers)
        .timeout(const Duration(seconds: 15));

    if (response.statusCode != 200) {
      throw HuzurApiException(
        "Dua akışı alınamadı.",
        statusCode: response.statusCode,
      );
    }

    final decoded = jsonDecode(utf8.decode(response.bodyBytes));
    if (decoded is! Map<String, dynamic>) {
      throw const HuzurApiException("Dua akışından geçersiz yanıt alındı.");
    }
    return decoded;
  }

  // Only the server can read the verified name. No client profile fallback.
  Future<Map<String, dynamic>> _privatePurchase(String uid, String path,
      {Map<String, String>? data}) async {
    final epoch = AppStartupService.epoch;
    final headers = await _accountHeaders(expectedUid: uid);
    final uri = _validatedBaseUri().resolve(path);
    final response = await (data == null
            ? _client.get(uri, headers: headers)
            : _client.post(uri,
                headers: {...headers, 'Content-Type': 'application/json'},
                body: jsonEncode(data)))
        .timeout(const Duration(seconds: 20));
    if (epoch != AppStartupService.epoch || AppStartupService.currentUid != uid) {
      throw const HuzurApiException('Session', statusCode: 401);
    }
    if (response.statusCode != 200) {
      throw HuzurApiException('Verification', statusCode: response.statusCode);
    }
    return jsonDecode(utf8.decode(response.bodyBytes)) as Map<String, dynamic>;
  }

  // Read the server-owned transaction set. This call never attaches a purchase.
  Future<Map<String, dynamic>> iosOwnership(String uid) =>
      _privatePurchase(uid, '/v1/ios/ownership');

  Future<String?> username(String uid, {String? claim,String? previous}) async {
    final result = await _privatePurchase(uid, '/v1/ios/username',
        data: claim == null ? null : {'username': claim, if(previous!=null)'previous':previous});
    if (!result.containsKey('username')) throw const FormatException('Account');
    return result['username'] as String?;
  }

  // Pending password users have no community UID. Authenticate only these
  // endpoints with their actual Firebase user, pinned to the current slot.
  Future<Map<String, dynamic>> _iosAccountPost(
    String action,
    Map<String, String> data, {
    String? pendingUid,
  }) async {
    final uri = _validatedBaseUri().resolve('/v1/ios/$action');
    final epoch = AppStartupService.epoch;
    bool unchanged() =>
        AppStartupService.epoch == epoch &&
        AppStartupService.auth.currentUser?.uid == pendingUid;
    if (!Platform.isIOS ||
        uri.userInfo.isNotEmpty ||
        uri.origin != const String.fromEnvironment('HUZUR_IOS_LOGIN_ORIGIN',
            defaultValue: 'https://185.246.113.16.nip.io') ||
        !unchanged()) {
      throw const HuzurApiException('Account');
    }
    final headers = <String, String>{
      'Content-Type': 'application/json',
      'Cache-Control': 'no-store',
    };
    if (pendingUid == null) {
      final token = await AppStartupService.attestation
          .getToken().timeout(const Duration(seconds: 10));
      if (token == null || token.isEmpty) {
        throw const HuzurApiException('App Check');
      }
      headers['X-Firebase-AppCheck'] = token;
    } else {
      headers.addAll(await _accountHeaders(expectedUid: pendingUid, fresh: true, activation: true));
    }
    if (!unchanged()) throw const HuzurApiException('Session');
    final request = http.Request('POST', uri)
      ..followRedirects = false
      ..headers.addAll(headers)
      ..bodyBytes = utf8.encode(jsonEncode(data));
    final response = await _client.send(request).timeout(const Duration(seconds: 25));
    final bytes = await response.stream.toBytes().timeout(const Duration(seconds: 5));
    if (!unchanged() || response.statusCode != 200) {
      throw HuzurApiException('Account', statusCode: response.statusCode);
    }
    final decoded = jsonDecode(utf8.decode(bytes));
    if (decoded is! Map<String, dynamic>) throw const FormatException('Account');
    return decoded;
  }

  // App Check plus a password proof. The server has no public handle lookup.
  Future<String> emailForLogin(String name, String password) async {
    final response = await _iosAccountPost('login', {
      'username': name, 'password': password,
    });
    return response['email'] as String;
  }

  Future<void> requestActivation(String uid, String locale) async {
    final response = await _iosAccountPost('activation/send',
        {'locale': locale}, pendingUid: uid);
    if (response['sent'] != true) throw const FormatException('Activation');
  }

  Future<void> cancelPendingActivation(String uid) async {
    final response=await _iosAccountPost('activation/cancel', const {},pendingUid:uid);
    if(response['cancelled']!=true) throw const FormatException('Activation');
  }

  Future<void> confirmActivation(String uid, String code) async {
    final response = await _iosAccountPost('activation/confirm',
        {'code': code}, pendingUid: uid);
    if (response['verified'] != true) throw const FormatException('Activation');
  }

  Future<void> requestPasswordReset(String email, String locale) async {
    final response = await _iosAccountPost('password/reset',
        {'email': email, 'locale': locale});
    if (response['accepted'] != true) throw const FormatException('Recovery');
  }

  Future<Map<String, dynamic>> playStatus(String uid,
          {String? product, String? token}) =>
      _privatePurchase(uid, '/v1/premium/play',
          data: product == null ? null : {'product': product, 'token': token!});
  Future<String> supportReference(String uid) async {
    final response =
        await _privatePurchase(uid, '/v1/premium/support-reference', data: {});
    final ref = response['reference'] as String;
    if (!PremiumServiceNotifier.validToken(ref)) {
      throw const FormatException('Reference');
    }
    return ref;
  }

  Future<Map<String, dynamic>> displayProfile(String owner,
      {int? revision, String? name}) async {
    final uri = _validatedBaseUri().resolve('/v1/me/display-name');
    final headers = await _accountHeaders(expectedUid: owner);
    if (AppStartupService.currentUid != owner) {
      throw const HuzurApiException('Session', statusCode: 401);
    }
    final response = await (revision == null
            ? _client.get(uri, headers: headers)
            : _client.put(uri,
                headers: {...headers, 'Content-Type': 'application/json'},
                body: jsonEncode({'display_name': name, 'revision': revision})))
        .timeout(const Duration(seconds: 10));
    if (response.statusCode != 200 || AppStartupService.currentUid != owner) {
      throw HuzurApiException('Profile', statusCode: response.statusCode);
    }
    final value =
        jsonDecode(utf8.decode(response.bodyBytes)) as Map<String, dynamic>;
    if (value['revision'] is! int ||
        (revision != null && value['revision'] != revision + 1)) {
      throw const FormatException('profile');
    }
    return value;
  }

  // Synchronize signed transactions only. This never publishes a prayer,
  // grants device access or claims an unowned legacy transaction.
  Future<void> syncPurchases(String uid, {String? recoveryToken, String? environment, Set<String>? missing}) async {
    final proofs = await PremiumServiceNotifier.communityProof(uid)
        .timeout(const Duration(seconds: 20));
    final rows = recoveryToken==null ? proofs : proofs.where((r) =>
        missing?.contains(r['transactionId']) == true &&
        PremiumServiceNotifier.recoverable(r, recoveryToken, environment)).toList();
    if(rows.isEmpty && recoveryToken!=null) return;
    await publishWithCommunityProof(
        rows: rows,
        expectedUid: uid,
        currentUid: () => AppStartupService.currentUid,
        verify: (proof) => verifyPremiumTransaction(
            signedTransaction: proof,
            expectedUid: uid,
            allowLegacyClaim: false),
        publish: () async => const <String, dynamic>{});
  }

  Future<Map<String, dynamic>> duaAuthorPreview(String owner) async {
    final headers = await _accountHeaders(expectedUid: owner);
    final response = await _client
        .get(_validatedBaseUri().resolve('/v1/dua/author-preview'),
            headers: headers)
        .timeout(const Duration(seconds: 4));
    if (response.statusCode != 200 || AppStartupService.currentUid != owner) {
      return const {};
    }
    return jsonDecode(utf8.decode(response.bodyBytes)) as Map<String, dynamic>;
  }

  Future<Map<String, dynamic>> submissionStatus(
      String owner, String operation) async {
    final headers = await _accountHeaders(expectedUid: owner);
    headers['Idempotency-Key'] = operation;
    final response = await _client
        .get(_validatedBaseUri().resolve('/v1/dua/submission'),
            headers: headers)
        .timeout(const Duration(seconds: 12));
    if (response.statusCode != 200 || AppStartupService.currentUid != owner) {
      throw DuaSubmission.uncertain;
    }
    return jsonDecode(utf8.decode(response.bodyBytes)) as Map<String, dynamic>;
  }

  static const _share = '/v1/dua/sharing';
  // Read every time, independently of feed visibility and of normal ads.
  // Public readiness cannot authorize an account.
  Future<void> requireDuaAds(String uid, {required bool pin}) async {
    if (defaultTargetPlatform != TargetPlatform.iOS) return;
    try {
      // A sharing pilot does not control existing, live pin reservations.
      // The authenticated begin/issue endpoints still enforce post ownership.
      if (pin) {
        final data = await _iosReadiness('/v1/dua/pins/readiness')
            .timeout(const Duration(seconds: 6));
        if (data['capability'] != 's2s-v2' ||
            data['build'] != '199.99.99' ||
            data['game_id'] != '800527360' ||
            data['placement'] != 'BP_Rewarded_iOS' ||
            data['phase'] != 'live' ||
            data['verified_pair'] != true) {
          throw DuaAdsBlocked.unavailable;
        }
        return;
      }
      final phase = await _iosSharingPhase().timeout(const Duration(seconds: 6));
      if (phase == 'off') throw DuaAdsBlocked.paused;
      // Authenticated status/check and /ad control each sharing pilot UID.
    } on DuaAdsBlocked {
      rethrow;
    } catch (_) {
      throw DuaAdsBlocked.unavailable;
    }
  }

  Future<bool> iosAccountsReady() async {
    final data = await _iosReadiness('/v1/ios/readiness')
        .timeout(const Duration(seconds: 6));
    return data['purpose'] == 'ios-accounts-v1' && data['ready'] == true;
  }

  Future<Map<String, dynamic>> _iosReadiness(String path) async {
    final request =
        http.Request('GET', _validatedBaseUri().resolve(path))
          ..followRedirects = false
          ..headers.addAll(const {
            'Accept': 'application/json',
            'Cache-Control': 'no-cache, no-store',
            'X-Huzur-Platform': 'ios',
          });
    final response = await _client.send(request);
    final bytes = <int>[];
    await for (final chunk in response.stream) {
      if (bytes.length + chunk.length > 2048) throw const FormatException();
      bytes.addAll(chunk);
    }
    if (response.statusCode != 200 ||
        response.headers['content-type']
                ?.split(';')
                .first
                .trim()
                .toLowerCase() !=
            'application/json' ||
        (response.headers['age'] ?? '0') != '0') {
      throw const FormatException();
    }
    final data = jsonDecode(utf8.decode(bytes));
    if (data is! Map<String, dynamic>) throw const FormatException();
    return data;
  }

  Future<String> _iosSharingPhase() async {
    final data = await _iosReadiness('$_share/readiness');
    if (data['platform'] != 'ios' ||
        data['purpose'] != 'share-v1' ||
        data['ready'] is! bool) {
      throw const FormatException();
    }
    return switch ((data['phase'], data['ready'])) {
      ('off', false) => 'off',
      ('pilot', true) => 'pilot',
      ('live', true) => 'live',
      _ => throw const FormatException(),
    };
  }

  @protected
  Future<Map<String, String>> postingHeaders(String uid) =>
      _accountHeaders(expectedUid: uid);

  Future<Map<String, dynamic>> shareStatus(String uid) =>
      _duaAuthenticatedPost('$_share/status', expectedUid: uid);
  Future<Map<String, dynamic>> checkShare(
          String uid, String body, String country, {bool reserve = false}) =>
      _duaAuthenticatedPost(reserve ? '$_share/ad' : '$_share/check',
          expectedUid: uid, body: {'body': body, 'country_code': country});

  Future<Map<String, dynamic>> createDuaPost({
    required String body,
    required String countryCode,
    required String expectedUid,
    String? operationId,
    String? authorPreview,
    String? creditId,
  }) async {
    return _duaAuthenticatedPost(
      '$_share/posts',
      creditId: creditId,
      expectedUid: expectedUid,
      body: {"body": body, "country_code": countryCode},
      operationId: operationId,
      authorPreview: authorPreview,
    );
  }

  // Only a refusal specific to this purchase permits trying another proof.
  // Never retry the actual post, auth failures, bad signatures or transport errors.
  static Future<Map<String, dynamic>> publishWithCommunityProof({
    required List<Map<Object?, Object?>> rows,
    required String expectedUid,
    required String? Function() currentUid,
    required Future<Map<String, dynamic>> Function(String) verify,
    required Future<Map<String, dynamic>> Function() publish,
  }) async {
    void checkSession() {
      if (expectedUid.trim().isEmpty || currentUid() != expectedUid) {
        throw const HuzurApiException('Session', statusCode: 401);
      }
    }

    checkSession();
    const denied = HuzurApiException('Premium', statusCode: 403);
    final candidates =
        PremiumServiceNotifier.communityCandidates(rows, DateTime.now());
    // iOS 15 omits the store. The server always checks the signed environment
    // against the authenticated UID's configured scope.
    final stores = candidates.map((row) => row['storeEnvironment']).toSet();
    if (stores.length > 1 ||
        stores.any((s) => s != null && s != 'Sandbox' && s != 'Production')) {
      throw denied;
    }
    final elapsed = Stopwatch()..start();
    const budget = Duration(seconds: 45);
    HuzurApiException? lastDenial;
    for (final row in candidates) {
      checkSession();
      if (PremiumServiceNotifier.storeKitEntitlement(row, DateTime.now()) ==
          null) {
        continue;
      }
      final remaining = budget - elapsed.elapsed;
      if (remaining <= Duration.zero) throw TimeoutException('Premium');
      final Map<String, dynamic> verified;
      try {
        verified =
            await verify(row['signedTransaction'] as String).timeout(remaining);
      } on HuzurApiException catch (error) {
        checkSession();
        final canTryAnother = switch ((error.statusCode, error.apiCode)) {
          (
            409,
            'purchase_already_bound' ||
                'purchase_account_or_environment_mismatch'
          ) ||
          (
            403,
            'legacy_claim_requires_review' || 'purchase_account_mismatch'
          ) =>
            true,
          _ => false,
        };
        if (!canTryAnother) rethrow;
        lastDenial = error;
        continue;
      }
      checkSession();
      if (matchesCommunityEntitlement(
          row, verified, expectedUid, DateTime.now())) {
        return publish();
      }
      // A refund or expiry can reach Apple before the device. Never accept
      // another plan from active_entitlements without its own signed proof.
      if (!_sameCommunityPurchase(row, verified, expectedUid) ||
          verified['verified'] != true ||
          verified['is_premium'] != false ||
          !{'inactive', 'expired', 'revoked'}.contains(verified['status'])) {
        throw denied;
      }
    }
    throw lastDenial ?? denied;
  }

  static bool _sameCommunityPurchase(
      Map<Object?, Object?> row, Map<String, dynamic> verified, String uid) {
    final original = verified['original_transaction_id']?.toString();
    final environment = verified['environment'];
    final store = row['storeEnvironment'];
    return uid.isNotEmpty &&
        (verified['uid'] ?? verified['firebase_uid']) == uid &&
        (verified['firebase_uid'] == null || verified['firebase_uid'] == uid) &&
        PremiumServiceNotifier.validAppleId(original) &&
        original == row['originalId'] &&
        {'Production', 'Sandbox'}.contains(environment) &&
        (store == null || store == environment) &&
        verified['product_id'] == row['productId'];
  }

  static bool matchesCommunityEntitlement(Map<Object?, Object?> row,
      Map<String, dynamic> verified, String uid, DateTime now) {
    if (!_sameCommunityPurchase(row, verified, uid)) return false;
    final local = PremiumServiceNotifier.storeKitEntitlement(row, now);
    final remote =
        PremiumServiceNotifier.entitlement(verified, uid: uid, now: now);
    return local != null && remote != null && local.plan == remote.plan;
  }

  Future<Map<String,dynamic>> comments(String post, String? uid, {String? parent, String? cursor}) async {
    final headers=uid==null ? <String,String>{} : await _accountHeaders(expectedUid:uid);
    final uri=_validatedBaseUri().resolve('/v1/dua/posts/${_commentId(post)}/comments').replace(queryParameters:{
      if (parent!=null) 'parent': _commentId(parent),
      if (cursor!=null) 'cursor':_commentId(cursor),
    });
    final response=await _client.get(uri,headers:headers).timeout(const Duration(seconds:12));
    if(response.statusCode!=200) throw HuzurApiException('Comments',statusCode:response.statusCode);
    return jsonDecode(utf8.decode(response.bodyBytes)) as Map<String,dynamic>;
  }

  static String _commentId(String value){
    if(!RegExp(r'^[a-f0-9]{8}-(?:[a-f0-9]{4}-){3}[a-f0-9]{12}$').hasMatch(value)) throw const FormatException();
    return value;
  }

  static String _retryPrefix(String uid) => 'comment.retry.${sha256.convert(utf8.encode(uid))}.';

  static Future<void> clearCommentRetries(String uid) async {
    final prefs=await SharedPreferences.getInstance();
    for(final k in prefs.getKeys().where((key)=>key.startsWith(_retryPrefix(uid)))) {
      await prefs.remove(k);
    }
  }

  /// Only a digest and a random operation ID survive an uncertain delivery.
  /// The server retains its operation record longer than this cache.
  static Future<String> commentAttempt(String uid, List<String?> intent,String proposed) async {
    final prefs=await SharedPreferences.getInstance();
    final now=DateTime.now().millisecondsSinceEpoch;
    final prefix=_retryPrefix(uid);
    final key=prefix+sha256.convert(utf8.encode(jsonEncode([uid,...intent]))).toString();
    for(final k in prefs.getKeys().where((k)=>k.startsWith(prefix))){
      final row=prefs.getStringList(k);
      final stamp=row==null||row.length!=2?null:int.tryParse(row.first);
      if(stamp==null || now-stamp>const Duration(hours:24).inMilliseconds){
        await prefs.remove(k);
      }else if(k==key){
        return row!.last;
      }
    }
    if(!await prefs.setStringList(key,[now.toString(),proposed])) throw StateError('Retry storage');
    return proposed;
  }

  Future<Map<String,dynamic>> writeComment(String post,String uid,String body,String operation,{String? target,String? preview}) async {
    final intent=[post,body,target,preview];
    final op=await commentAttempt(uid,intent,operation);
    final result=await _duaAuthenticatedPost('/v1/dua/posts/${_commentId(post)}/comments',expectedUid:uid,operationId:op,body:{
        'body':body, if(target!=null)'reply_to':_commentId(target), if(preview!=null)'preview':preview,
    });
    if(result['created']==true && result['id'] is String){
      final prefs=await SharedPreferences.getInstance();
      final key=_retryPrefix(uid)+sha256.convert(utf8.encode(jsonEncode([uid,...intent]))).toString();
      if(prefs.getStringList(key)?.last==op) await prefs.remove(key);
    }
    return result;
  }

  Future<Map<String,dynamic>> moderateComment(String id,String uid,String action,{String? reason}){
    if(!const {'report','block','delete'}.contains(action)) throw const FormatException();
    return _duaAuthenticatedPost('/v1/dua/comments/${_commentId(id)}/$action',expectedUid:uid,body:{if(reason!=null)'reason':reason});
  }

  Future<Map<String, dynamic>> amenDuaPost(String postId) {
    return _duaAuthenticatedPost(
        "/v1/dua/posts/${Uri.encodeComponent(postId)}/amin");
  }

  Future<Map<String, dynamic>> notificationPrayer(String uid, String event) =>
    _privatePurchase(uid,'/v1/ios/notifications/${_commentId(event)}');

  Future<void> retireCommunityToken(String uid,String token) async {
    await _privatePurchase(uid,'/v1/ios/push/retire',data:{'token':token});
  }

  Future<Map<String, dynamic>> registerFcmToken({
    required String token,
    required String expectedUid,
    required String platform,
    String? language,
  }) {
    return _duaAuthenticatedPost(
      "/v1/me/fcm-token",
      expectedUid: expectedUid,
      body: {"token": token, "platform": platform,if(language!=null)"language":language},
    );
  }

  Future<Map<String, dynamic>> reportDuaPost({
    required String postId,
    required String reason,
    required String expectedUid,
  }) {
    return _duaAuthenticatedPost(
      "/v1/dua/posts/${Uri.encodeComponent(postId)}/report",
      expectedUid: expectedUid,
      body: {"reason": reason},
    );
  }

  Future<Map<String, dynamic>> getBlockedDuaUsers({required String expectedUid}) async {
    final headers = await _accountHeaders(expectedUid: expectedUid);
    final response = await _client
        .get(_validatedBaseUri().resolve("/v1/dua/blocks"), headers: headers)
        .timeout(const Duration(seconds: 15));
    if (response.statusCode != 200) {
      throw HuzurApiException(
        "Engellenen kullanıcılar alınamadı.",
        statusCode: response.statusCode,
      );
    }
    final decoded = jsonDecode(utf8.decode(response.bodyBytes));
    if (decoded is! Map<String, dynamic>) {
      throw const HuzurApiException("Engelleme yanıtı okunamadı.");
    }
    return decoded;
  }

  Future<Map<String, dynamic>> blockDuaUser(String post, {required String expectedUid}) =>
      _duaAuthenticatedPost('/v1/dua/posts/${_commentId(post)}/block',expectedUid:expectedUid);

  Future<Map<String, dynamic>> unblockDuaUser(String publicId, {required String expectedUid}) async {
    final headers = await _accountHeaders(expectedUid: expectedUid);
    final uri = _validatedBaseUri().resolve(
      "/v1/dua/users/${Uri.encodeComponent(publicId)}/block",
    );
    final response = await _client
        .delete(uri, headers: headers)
        .timeout(const Duration(seconds: 15));
    if (response.statusCode != 200) {
      throw HuzurApiException(
        "Kullanıcı engeli kaldırılamadı.",
        statusCode: response.statusCode,
      );
    }
    final decoded = jsonDecode(utf8.decode(response.bodyBytes));
    if (decoded is! Map<String, dynamic>) {
      throw const HuzurApiException("Engel kaldırma yanıtı okunamadı.");
    }
    return decoded;
  }

  Future<Map<String, dynamic>> deleteMyAccount(
      {required String expectedUid}) async {
    final headers = await _accountHeaders(expectedUid: expectedUid, fresh:true);
    final response = await _client
        .delete(_validatedBaseUri().resolve("/v1/me"), headers: headers)
        .timeout(const Duration(seconds: 30));
    if (response.statusCode != 200) {
      throw HuzurApiException(
        "Hesaba bağlı sunucu verileri silinemedi.",
        statusCode: response.statusCode,
      );
    }
    final decoded = jsonDecode(utf8.decode(response.bodyBytes));
    if (decoded is! Map<String, dynamic> || decoded["deleted"] != true) {
      throw const HuzurApiException(
          "Hesap silme sunucu tarafından doğrulanamadı.");
    }
    return decoded;
  }

  Future<Map<String, dynamic>> deleteDuaPost(String postId, {required String expectedUid}) async {
    final headers = await _accountHeaders(expectedUid: expectedUid);
    final uri = _validatedBaseUri().resolve(
      "/v1/dua/posts/${Uri.encodeComponent(postId)}",
    );
    final response = await _client
        .delete(uri, headers: headers)
        .timeout(const Duration(seconds: 15));
    if (response.statusCode != 200) {
      throw HuzurApiException(
        "Dua silinemedi.",
        statusCode: response.statusCode,
      );
    }
    final decoded = jsonDecode(utf8.decode(response.bodyBytes));
    if (decoded is! Map<String, dynamic> || decoded["deleted"] != true) {
      throw const HuzurApiException("Dua silme işlemi doğrulanamadı.");
    }
    return decoded;
  }

  Future<String> getPremiumAccountToken({required String expectedUid}) async {
    final response = await _client
        .post(
          _validatedBaseUri().resolve("/v1/premium/account-token"),
          headers: await _accountHeaders(expectedUid: expectedUid),
        )
        .timeout(const Duration(seconds: 20));

    if (response.statusCode != 200) {
      throw HuzurApiException(
        "Premium hesap tokenı alınamadı.",
        statusCode: response.statusCode,
      );
    }

    final decoded = jsonDecode(utf8.decode(response.bodyBytes));
    if (decoded is! Map<String, dynamic>) {
      throw const HuzurApiException(
          "Premium sunucusundan geçersiz yanıt alındı.");
    }

    final token = decoded["app_account_token"];
    if (token is! String || token.isEmpty) {
      throw const HuzurApiException(
          "Apple hesap tokenı yanıt içinde bulunamadı.");
    }
    return token;
  }

  Future<Map<String, dynamic>> verifyPremiumTransaction({
    required String signedTransaction,
    required bool allowLegacyClaim,
    required String expectedUid,
  }) async {
    if (allowLegacyClaim) {
      throw ArgumentError('Unbound legacy purchases cannot be claimed.');
    }
    Future<http.Response> verify(bool fresh) async {
      final headers =
          await _accountHeaders(expectedUid: expectedUid, fresh: fresh);
      headers["Content-Type"] = "application/json";

      return await _client
          .post(
            _validatedBaseUri().resolve("/v1/premium/verify"),
            headers: headers,
            body: jsonEncode({
              "signed_transaction": signedTransaction,
              "allow_legacy_claim": false,
            }),
          )
          .timeout(const Duration(seconds: 30));
    }

    // A single refresh for /verify only. Never replay a publishing POST.
    var response = await verify(false);
    if (response.statusCode == 401 &&
        AppStartupService.currentUid == expectedUid) {
      response = await verify(true);
    }
    return decodePremiumVerification(response);
  }

  static String? errorCode(http.Response response) {
    String? code;
    try {
      final error = jsonDecode(utf8.decode(response.bodyBytes));
      if (error is Map) {
        final detail = error['code'] ?? error['error'] ?? error['detail'];
        final value = detail is Map ? detail['code'] : detail;
        // The 30.0 endpoint has one older, human-readable token error.
        if (response.statusCode == 403 &&
            value ==
                'Apple purchase account token does not match this Huzur account.') {
          code = 'purchase_account_mismatch';
        } else if (response.statusCode == 403 &&
            value ==
                'Dua paylaşımı için sunucuda doğrulanmış aktif Huzur Özel gerekir.') {
          code = 'community_link_required';
        } else if (value is String &&
            RegExp(r'^[a-z_]{1,64}$').hasMatch(value)) {
          code = value;
        }
      }
    } on FormatException {
      // Never retry or expose a proxy error page as an ownership response.
    }
    return code;
  }

  static Map<String, dynamic> decodePremiumVerification(
      http.Response response) {
    if (response.statusCode != 200) {
      final code = errorCode(response);
      throw HuzurApiException(
        "Apple satın alımı Huzur sunucusunda doğrulanamadı.",
        statusCode: response.statusCode,
        apiCode: code,
      );
    }

    final decoded = jsonDecode(utf8.decode(response.bodyBytes));
    if (decoded is! Map<String, dynamic>) {
      throw const HuzurApiException("Premium doğrulama yanıtı okunamadı.");
    }
    return decoded;
  }

  void close() {
    _client.close();
  }
}
