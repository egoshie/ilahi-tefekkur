import 'package:firebase_auth/firebase_auth.dart';

import 'app_startup_service.dart';
import 'huzur_api_service.dart';

/// One screen, one Firebase slot. An unfinished registration can be resumed
/// in the same slot without keeping the password or the code in preferences.
class IosAccountService {
  final _epoch = AppStartupService.epoch;
  late final _auth = AppStartupService.auth;
  final _api = HuzurApiService();
  String? _pendingUid;
  bool _closed = false;

  bool get current => !_closed && AppStartupService.epoch == _epoch;

  void close() {
    _closed = true;
    _api.close();
  }

  void _check() {
    if (!current) throw const HuzurApiException('Session');
  }

  Future<void> _signedOut({required bool appCheck}) async {
    if (appCheck) {
      await AppStartupService.ensureFirebaseReady();
    } else {
      await AppStartupService.ensureFirebaseCoreReady();
    }
    _check();
    if (_auth.currentUser != null) throw const HuzurApiException('Session');
  }

  User _user() {
    _check();
    final user = _auth.currentUser;
    if (user == null ||
        !AppStartupService.passwordUser(user) ||
        (_pendingUid != null && user.uid != _pendingUid)) {
      throw const HuzurApiException('Session');
    }
    _pendingUid = user.uid;
    return user;
  }

  static Future<bool> ready() async {
    final api = HuzurApiService();
    try {
      return await api.iosAccountsReady();
    } catch (_) {
      return false;
    } finally {
      api.close();
    }
  }

  Future<void> reset(String email, String locale) async {
    await _signedOut(appCheck: true);
    await _api.requestPasswordReset(email, locale);
  }

  /// Return true only when the authenticated account is already verified.
  Future<bool> authenticate(String identifier, String password,
      {required bool register}) async {
    final byName = !identifier.contains('@');
    await _signedOut(appCheck: register || byName);
    final email =
        byName ? await _api.emailForLogin(identifier, password) : identifier;
    _check();
    if (_auth.currentUser != null) throw const HuzurApiException('Session');
    if (register) {
      if (!await _api.iosAccountsReady()) {
        throw const HuzurApiException('Paused');
      }
      final policy = await _auth
          .validatePassword(_auth, password)
          .timeout(const Duration(seconds: 12));
      if (!policy.isValid) throw FirebaseAuthException(code: 'weak-password');
      _check();
      if (_auth.currentUser != null) throw const HuzurApiException('Session');
    }
    final result = await (register
            ? _auth.createUserWithEmailAndPassword(
                email: email, password: password)
            : _auth.signInWithEmailAndPassword(
                email: email, password: password))
        .timeout(const Duration(seconds: 30));
    _pendingUid = result.user?.uid;
    if (_pendingUid == null) throw const HuzurApiException('Session');
    if (!_user().emailVerified) return false;
    await _refreshVerifiedAccount();
    return true;
  }

  Future<void> sendCode(String locale) async {
    final uid = _user().uid;
    await AppStartupService.ensureFirebaseReady();
    if (_user().emailVerified) throw const HuzurApiException('Account');
    await _api.requestActivation(uid, locale);
  }

  Future<void> verify(String code) async {
    final uid = _user().uid;
    await AppStartupService.ensureFirebaseReady();
    // Reload before a retry as the preceding confirmation may have succeeded
    // even if the client missed the response.
    await _user().reload().timeout(const Duration(seconds: 12));
    if (!_user().emailVerified) {
      await _api.confirmActivation(uid, code);
      await _user().reload().timeout(const Duration(seconds: 12));
    }
    await _refreshVerifiedAccount();
  }

  Future<void> _refreshVerifiedAccount() async {
    final user = _user();
    if (!user.emailVerified) throw const HuzurApiException('Activation');
    final token =
        await user.getIdToken(true).timeout(const Duration(seconds: 12));
    if (token == null || token.isEmpty || !_user().emailVerified) {
      throw const HuzurApiException('Session');
    }
  }

  Future<void> claim(String handle) async {
    final uid = _user().uid;
    await AppStartupService.ensureFirebaseReady();
    if (!_user().emailVerified || AppStartupService.currentUid != uid) {
      throw const HuzurApiException('Session');
    }
    if (await _api.username(uid, claim: handle) != handle) {
      throw const HuzurApiException('Account');
    }
  }
}
