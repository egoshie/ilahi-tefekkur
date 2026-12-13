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

  // Only a registered Apple session owns Huzur account benefits.
  static String? appleUid(User? user) {
    if (user == null ||
        user.isAnonymous ||
        user.uid.trim().isEmpty ||
        !user.providerData.any((p) => p.providerId == 'apple.com')) {
      return null;
    }
    return user.uid;
  }

  static String? get currentUid => Firebase.apps.isEmpty
      ? null
      : appleUid(FirebaseAuth.instance.currentUser);

  static Future<void>? _firebaseReady;
  static Future<void>? _backgroundReady;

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
    await ensureFirebaseReady().timeout(const Duration(seconds: 12));
    final auth = FirebaseAuth.instance;
    yield auth.currentUser;
    yield* auth.authStateChanges();
  }

  static Future<void> _initializeFirebase() async {
    if (Firebase.apps.isEmpty) {
      await Firebase.initializeApp(
        options: DefaultFirebaseOptions.currentPlatform,
      );
    }
    await FirebaseAppCheck.instance.activate(
      providerApple: const AppleDeviceCheckProvider(),
    );
  }

  static Future<void> initializeBackgroundServices() {
    return _backgroundReady ??= _initializeBackgroundServices();
  }

  static Future<void> _initializeBackgroundServices() async {
    try {
      await ensureFirebaseReady();
    } catch (error, stackTrace) {
      debugPrint('Huzur Firebase startup failed: $error');
      debugPrintStack(stackTrace: stackTrace);
      return;
    }

    try {
      await NotificationAndWidgetService.instance
          .initialize()
          .timeout(const Duration(seconds: 15));
    } catch (error, stackTrace) {
      debugPrint('Huzur notification startup failed: $error');
      debugPrintStack(stackTrace: stackTrace);
    }

    try {
      await CommunityPushService.instance.initialize();
    } catch (error, stackTrace) {
      debugPrint('Huzur community push startup failed: $error');
      debugPrintStack(stackTrace: stackTrace);
    }
  }
}
