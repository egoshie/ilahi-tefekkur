import 'dart:io';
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

  // Only a registered Google or Apple session owns Huzur account benefits.
  static String? accountUid(User? user) {
    if (user == null ||
        user.isAnonymous ||
        user.uid.trim().isEmpty ||
        !user.providerData.any((p) =>
            p.providerId == 'apple.com' || p.providerId == 'google.com')) {
      return null;
    }
    return user.uid;
  }

  static String? get currentUid => Firebase.apps.isEmpty
      ? null
      : accountUid(FirebaseAuth.instance.currentUser);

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
    final auth = FirebaseAuth.instance;
    yield auth.currentUser;
    yield* auth.authStateChanges();
  }

  static Future<void> _initializeCore() async {
    if (Firebase.apps.isEmpty) {
      await Firebase.initializeApp(
        options: DefaultFirebaseOptions.currentPlatform,
      );
    }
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
