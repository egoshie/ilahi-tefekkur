import 'dart:io';
import 'dart:async';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_app_check/firebase_app_check.dart';
import 'package:flutter/foundation.dart';

import '../../firebase_options.dart';
import 'community_push_service.dart';
import 'notification_service.dart';

/// Starts non-visual services after Huzur has drawn its first frame.
/// Firebase-dependent screens can await [ensureFirebaseReady].
class AppStartupService {
  AppStartupService._();

  // Firebase, including its native Keychain storage, owns both sessions.
  // Persist only the selected slot. Never copy credentials between apps.
  static const _otherName = 'huzur-ios-second';
  static const _slotKey = 'huzur.ios.activeSlot.v1';
  static final _events = StreamController<User?>.broadcast();
  static StreamSubscription<User?>? _session;
  static bool _second = false;
  static bool _ready = false;
  static int _epoch = 0;
  static int get epoch => _epoch;
  static FirebaseApp get app => _second ? Firebase.app(_otherName) : Firebase.app();
  static FirebaseAuth get auth => FirebaseAuth.instanceFor(app: app);
  static FirebaseAppCheck get attestation => FirebaseAppCheck.instanceFor(app: app);

  static Future<FirebaseApp>? _alternate;
  static Future<FirebaseApp> _secondary() {
    if (!Platform.isIOS) throw UnsupportedError('iOS');
    return _alternate ??= _openAlternate().catchError((Object e, StackTrace st) {
      _alternate = null;
      Error.throwWithStackTrace(e, st);
    });
  }

  static Future<FirebaseApp> _openAlternate() async {
    final secondary = Firebase.apps.any((a) => a.name == _otherName)
        ? Firebase.app(_otherName)
        : await Firebase.initializeApp(name: _otherName, options: Firebase.app().options);
    if (secondary.options.projectId != Firebase.app().options.projectId ||
        secondary.options.appId != Firebase.app().options.appId) {
      throw StateError('Account project');
    }
    await FirebaseAppCheck.instanceFor(app: secondary)
        .activate(providerApple: const AppleDeviceCheckProvider());
    return secondary;
  }

  static Future<FirebaseAuth> otherAuth() async {
    await ensureFirebaseCoreReady();
    return FirebaseAuth.instanceFor(app: _second ? Firebase.app() : await _secondary());
  }

  static void _observe() {
    final id = ++_epoch;
    final selected = auth;
    unawaited(_session?.cancel());
    _session = selected.userChanges().listen((u) {
      if (id == _epoch && u?.uid == selected.currentUser?.uid) {
        _events.add(u);
      }
    }, onError: (Object error, StackTrace trace) {
      if (id == _epoch) _events.addError(error, trace);
    });
  }

  static bool _changing = false;

  static bool canSwitch({
    required int expectedEpoch,
    required int currentEpoch,
    required String? previous,
    required String? current,
    required String? next,
    required String? stored,
  }) => currentEpoch == expectedEpoch && current == previous &&
      stored == next && current != stored;

  static Future<void> selectOther({
    required FirebaseAuth target,
    required String? previous,
    required String? next,
    required int expectedEpoch,
  }) async {
    if (!Platform.isIOS || _changing) throw StateError('Session');
    _changing = true;
    try {
      final other = await otherAuth();
      final prefs = await SharedPreferences.getInstance();
      bool matches() => target.app.name == other.app.name && canSwitch(
          expectedEpoch: expectedEpoch, currentEpoch: _epoch,
          previous: previous, current: auth.currentUser?.uid,
          next: next, stored: other.currentUser?.uid);
      if (!matches()) throw StateError('Session');
      if (!await prefs.setBool(_slotKey, !_second)) throw StateError('Slot');
      if (!matches()) {
        await prefs.setBool(_slotKey, _second);
        throw StateError('Session');
      }
      _second = !_second;
      _observe();
      _events.add(auth.currentUser);
    } finally {
      _changing = false;
    }
  }

  static bool passwordUser(User user) =>
      user.providerData.any((p) => p.providerId == 'password');

  static String? accountUid(User? user) {
    if (user == null ||
        user.isAnonymous ||
        user.uid.trim().isEmpty ||
        !user.providerData.any((p) =>
            p.providerId == 'apple.com' || p.providerId == 'google.com' ||
            (Platform.isIOS && p.providerId == 'password' && user.emailVerified))) {
      return null;
    }
    return user.uid;
  }

  static bool get pendingVerification {
    if (!Platform.isIOS || !_ready || Firebase.apps.isEmpty) return false;
    final user = auth.currentUser;
    return user != null && passwordUser(user) && !user.emailVerified &&
        accountUid(user) == null;
  }

  static String? get currentUid => !_ready || Firebase.apps.isEmpty
      ? null : accountUid(auth.currentUser);

  static Future<void>? _coreReady;
  static Future<void>? _firebaseReady;
  static Future<void>? _backgroundReady;

  // Account restoration and the login UI must not depend on successful
  // App Check attestation. Network features still await the full readiness.
  static Future<void> ensureFirebaseCoreReady() {
    if (!kIsWeb && !Platform.isAndroid && !Platform.isIOS) {
      return Future.error(UnsupportedError('Firebase requires iOS or Android'));
    }
    return _coreReady ??= _initializeCore()
        .timeout(const Duration(seconds: 15))
        .catchError((Object error, StackTrace stack) {
      _coreReady = null;
      Error.throwWithStackTrace(error, stack);
    });
  }

  static Future<void> ensureFirebaseReady() {
    return _firebaseReady ??= _initializeFirebase()
        .timeout(const Duration(seconds: 20))
        .catchError((Object error, StackTrace stack) {
      _firebaseReady = null;
      Error.throwWithStackTrace(error, stack);
    });
  }

  // Emit the restored session as soon as Firebase is ready. Waiting for the
  // first auth event alone leaves screens blocked if the plugin is unavailable.
  static Stream<User?> authChanges() async* {
    await ensureFirebaseCoreReady().timeout(const Duration(seconds: 12));
    yield* Stream<User?>.multi((sink) {
      final sub = _events.stream.listen((u) {
        if (auth.currentUser?.uid == u?.uid) sink.add(u);
      }, onError: sink.addError);
      sink.onCancel = sub.cancel;
      sink.add(auth.currentUser);
    });
  }

  static Future<void> _initializeCore() async {
    if (Firebase.apps.isEmpty) {
      await Firebase.initializeApp(
        options: DefaultFirebaseOptions.currentPlatform,
      );
    }
    if (Platform.isIOS && (await SharedPreferences.getInstance()).getBool(_slotKey) == true) {
      await _secondary();
      _second = true;
    }
    _ready = true;
    _observe();
  }

  static Future<void> _initializeFirebase() async {
    await ensureFirebaseCoreReady();
    await FirebaseAppCheck.instance.activate(
      providerAndroid: const AndroidPlayIntegrityProvider(),
      providerApple: const AppleDeviceCheckProvider(),
    );
  }

  static Future<void> initializeBackgroundServices() {
    return _backgroundReady ??= _initializeBackgroundServices();
  }

  static Future<void> _initializeBackgroundServices() async {
    // A failed App Check request must not prevent local reminders or widgets.
    await Future.wait([_startNotifications(), _startPush()]);
  }

  static Future<void> _startNotifications() async {
    try {
      await NotificationAndWidgetService.instance
          .initialize()
          .timeout(const Duration(seconds: 15));
    } catch (error) {
      debugPrint('Local notifications: ${error.runtimeType}');
    }
  }

  static Future<void> _startPush() async {
    try {
      await ensureFirebaseReady();
      await CommunityPushService.instance
          .initialize()
          .timeout(const Duration(seconds: 15));
    } catch (error) {
      debugPrint('Community push: ${error.runtimeType}');
    }
  }
}
