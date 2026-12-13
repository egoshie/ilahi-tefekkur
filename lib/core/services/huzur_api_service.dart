import "dart:async";
import "dart:convert";

import "package:firebase_app_check/firebase_app_check.dart";
import "package:firebase_auth/firebase_auth.dart";
import "package:http/http.dart" as http;

import 'app_startup_service.dart';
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

  @override
  String toString() =>
      "HuzurApiException: $message (HTTP $statusCode, $apiCode)";
}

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
      headers: {"Accept": "application/json"},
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

  Future<Map<String, String>> _accountHeaders({String? expectedUid}) async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null || (expectedUid != null && user.uid != expectedUid)) {
      throw const HuzurApiException(
        "Bu işlem için Apple hesabıyla giriş yapmalısın.",
        statusCode: 401,
      );
    }

    final idToken = await user.getIdToken().timeout(const Duration(seconds: 7));
    final appCheckToken = await FirebaseAppCheck.instance
        .getToken()
        .timeout(const Duration(seconds: 7));

    if (idToken == null ||
        idToken.isEmpty ||
        appCheckToken == null ||
        appCheckToken.isEmpty) {
      throw const HuzurApiException("Güvenlik tokenları alınamadı.");
    }

    if (FirebaseAuth.instance.currentUser?.uid != user.uid) {
      throw const HuzurApiException('Oturum değişti.', statusCode: 401);
    }

    return {
      "Accept": "application/json",
      "Authorization": "Bearer $idToken",
      "X-Firebase-AppCheck": appCheckToken,
    };
  }

  Future<Map<String, dynamic>> _duaAuthenticatedPost(
    String path, {
    Map<String, dynamic>? body,
    String? expectedUid,
  }) async {
    final headers = await _accountHeaders(expectedUid: expectedUid);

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
      throw HuzurApiException(
        "Dua işlemi tamamlanamadı.",
        statusCode: response.statusCode,
        apiCode: apiCode,
        serverDetail: serverDetail,
      );
    }

    final decoded = jsonDecode(utf8.decode(response.bodyBytes));
    if (decoded is! Map<String, dynamic>) {
      throw const HuzurApiException("Sunucudan geçersiz yanıt alındı.");
    }
    return decoded;
  }

  Future<Map<String, dynamic>> getDuaPosts({int limit = 30}) async {
    final user = FirebaseAuth.instance.currentUser;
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

  Future<Map<String, dynamic>> createDuaPost({
    required String body,
    required String countryCode,
    required String expectedUid,
  }) async {
    // No Premium flag is sent. Only the server can authorize posting and it
    // must re-check ownership and expiry atomically on /v1/dua/posts.
    await AppStartupService.ensureFirebaseReady();
    final row = await PremiumServiceNotifier.communityProof(expectedUid);
    final proof = row?['signedTransaction'];
    if (row == null ||
        proof is! String ||
        proof.split('.').length != 3 ||
        AppStartupService.currentUid != expectedUid) {
      throw const HuzurApiException('Premium', statusCode: 403);
    }
    Map<String, dynamic> verified;
    try {
      verified = await verifyPremiumTransaction(
          signedTransaction: proof,
          expectedUid: expectedUid,
          allowLegacyClaim: false);
    } on HuzurApiException catch (error) {
      // Some older servers require an explicit retry even for renewals of
      // transactions already bound to this user. Never claim an unowned JWS.
      if (!isMissingTokenError(row, error) ||
          AppStartupService.currentUid != expectedUid) {
        rethrow;
      }
      final existing = await getMyPremiumStatus(expectedUid: expectedUid);
      if (AppStartupService.currentUid != expectedUid ||
          !hasExistingOwner(row, existing, expectedUid, DateTime.now())) {
        rethrow;
      }
      verified = await verifyPremiumTransaction(
          signedTransaction: proof,
          expectedUid: expectedUid,
          allowLegacyClaim: true);
      if (!hasExistingOwner(row, verified, expectedUid, DateTime.now())) {
        throw const HuzurApiException('Ownership', statusCode: 403);
      }
    }
    if (AppStartupService.currentUid != expectedUid ||
        !matchesCommunityEntitlement(
            row, verified, expectedUid, DateTime.now())) {
      throw const HuzurApiException('Premium', statusCode: 403);
    }
    return _duaAuthenticatedPost(
      "/v1/dua/posts",
      expectedUid: expectedUid,
      body: {
        "body": body,
        "country_code": countryCode,
      },
    );
  }

  static bool isMissingTokenError(
          Map<Object?, Object?> row, HuzurApiException error) =>
      row['hasAppAccountToken'] == false &&
      {400, 403, 409, 422}.contains(error.statusCode) &&
      const {
        'legacy_claim_requires_review',
        'legacy_claim_required',
        'missing_app_account_token',
        'app_account_token_required'
      }.contains(error.apiCode);

  static bool hasExistingOwner(Map<Object?, Object?> row,
      Map<String, dynamic> existing, String uid, DateTime now) {
    final original = row['originalId'];
    return row['hasAppAccountToken'] == false &&
        original is String &&
        RegExp(r'^[1-9][0-9]*$').hasMatch(original) &&
        (existing['firebase_uid'] == uid || existing['uid'] == uid) &&
        existing['original_transaction_id']?.toString() == original &&
        matchesCommunityEntitlement(row, existing, uid, now);
  }

  static bool matchesCommunityEntitlement(Map<Object?, Object?> row,
      Map<String, dynamic> verified, String uid, DateTime now) {
    final local = PremiumServiceNotifier.storeKitEntitlement(row, now);
    final remote =
        PremiumServiceNotifier.entitlement(verified, uid: uid, now: now);
    final original = verified['original_transaction_id'];
    return local != null &&
        remote != null &&
        local.plan == remote.plan &&
        (original == null || original.toString() == row['originalId']);
  }

  Future<Map<String, dynamic>> amenDuaPost(String postId) {
    return _duaAuthenticatedPost(
        "/v1/dua/posts/${Uri.encodeComponent(postId)}/amin");
  }

  Future<Map<String, dynamic>> registerFcmToken({
    required String token,
    required String expectedUid,
    required String platform,
  }) {
    return _duaAuthenticatedPost(
      "/v1/me/fcm-token",
      expectedUid: expectedUid,
      body: {"token": token, "platform": platform},
    );
  }

  Future<Map<String, dynamic>> reportDuaPost({
    required String postId,
    required String reason,
  }) {
    return _duaAuthenticatedPost(
      "/v1/dua/posts/${Uri.encodeComponent(postId)}/report",
      body: {"reason": reason},
    );
  }

  Future<Map<String, dynamic>> getBlockedDuaUsers() async {
    final headers = await _accountHeaders();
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

  Future<Map<String, dynamic>> blockDuaUser(String publicId) {
    return _duaAuthenticatedPost(
      "/v1/dua/users/${Uri.encodeComponent(publicId)}/block",
    );
  }

  Future<Map<String, dynamic>> unblockDuaUser(String publicId) async {
    final headers = await _accountHeaders();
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
    final headers = await _accountHeaders(expectedUid: expectedUid);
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

  Future<Map<String, dynamic>> deleteDuaPost(String postId) async {
    final headers = await _accountHeaders();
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
    final headers = await _accountHeaders(expectedUid: expectedUid);
    headers["Content-Type"] = "application/json";

    final response = await _client
        .post(
          _validatedBaseUri().resolve("/v1/premium/verify"),
          headers: headers,
          body: jsonEncode({
            "signed_transaction": signedTransaction,
            "allow_legacy_claim": allowLegacyClaim,
          }),
        )
        .timeout(const Duration(seconds: 30));

    if (response.statusCode != 200) {
      String? code;
      try {
        final error = jsonDecode(utf8.decode(response.bodyBytes));
        if (error is Map) {
          final detail = error['code'] ?? error['error'] ?? error['detail'];
          final value = detail is Map ? detail['code'] : detail;
          if (value is String && RegExp(r'^[a-z_]{1,64}$').hasMatch(value)) {
            code = value;
          }
        }
      } on FormatException {
        // Never retry or expose a proxy error page as an ownership response.
      }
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

  Future<Map<String, dynamic>> getMyPremiumStatus(
      {required String expectedUid}) async {
    final response = await _client
        .get(
          _validatedBaseUri().resolve("/v1/premium/me"),
          headers: await _accountHeaders(expectedUid: expectedUid),
        )
        .timeout(const Duration(seconds: 20));

    if (response.statusCode != 200) {
      throw HuzurApiException(
        "Premium hesap durumu alınamadı.",
        statusCode: response.statusCode,
      );
    }

    final decoded = jsonDecode(utf8.decode(response.bodyBytes));
    if (decoded is! Map<String, dynamic>) {
      throw const HuzurApiException("Premium hesap yanıtı okunamadı.");
    }
    return decoded;
  }

  void close() {
    _client.close();
  }
}
