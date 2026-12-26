import 'dart:async';
import 'dart:io' show Platform;

import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';

import 'huzur_api_service.dart';
import 'app_startup_service.dart';
import 'notification_service.dart';

/// Registers the signed-in device with Huzur API and displays in-app FCM alerts.
class CommunityPushService {
  CommunityPushService._();

  static final CommunityPushService instance = CommunityPushService._();

  final FirebaseMessaging _messaging = FirebaseMessaging.instance;
  final HuzurApiService _api = HuzurApiService();
  StreamSubscription<User?>? _authSubscription;
  StreamSubscription<String>? _tokenSubscription;
  StreamSubscription<RemoteMessage>? _messageSubscription;
  bool _initialized = false;
  String? _registeredUid;

  Future<void> retireToken(String uid) async {
    if (!_initialized || AppStartupService.currentUid != uid) return;
    _registeredUid = null;
    try {
      await _messaging.unregister().timeout(const Duration(seconds: 6));
    } catch (error) {
      _onError(error);
    }
  }

  void _onError(Object e) {
    debugPrint('Community notification: ${e.runtimeType}');
  }

  Future<void> initialize() async {
    if (_initialized) return;
    _initialized = true;

    _messageSubscription = FirebaseMessaging.onMessage.listen((message) {
      unawaited(_showForegroundMessage(message).catchError(_onError));
    }, onError: _onError);

    // Legacy FCM tokens are required by the current backend.
    // ignore: deprecated_member_use
    _tokenSubscription = _messaging.onTokenRefresh.listen((token) {
      final uid = _registeredUid;
      if (uid != null) unawaited(_registerToken(token, uid));
    }, onError: _onError);

    _authSubscription = FirebaseAuth.instance.authStateChanges().listen((user) {
      final uid = AppStartupService.accountUid(user);
      _registeredUid = null;
      if (uid != null) unawaited(_requestPermissionAndRegister(uid));
    }, onError: _onError);
    // authStateChanges also emits the restored account at startup.
  }

  Future<void> _requestPermissionAndRegister(String uid) async {
    if (AppStartupService.currentUid != uid) return;
    try {
      final settings = await _messaging.requestPermission(
        alert: true,
        badge: true,
        sound: true,
        provisional: false,
      );
      final granted =
          settings.authorizationStatus == AuthorizationStatus.authorized ||
              settings.authorizationStatus == AuthorizationStatus.provisional;

      if (!granted || !_initialized || AppStartupService.currentUid != uid) {
        return;
      }
      _registeredUid = uid;

      // Foreground FCM messages are rendered through the existing local
      // notification plugin so they look consistent with Huzur alerts.
      await _messaging.setForegroundNotificationPresentationOptions(
        alert: false,
        badge: false,
        sound: false,
      );
      await _registerCurrentToken(uid);
    } catch (error) {
      debugPrint('Huzur push permission setup: ${error.runtimeType}');
    }
  }

  Future<void> _registerCurrentToken(String uid) async {
    try {
      // On iOS the APNs token can arrive shortly after Firebase initialization.
      if (!kIsWeb && Platform.isIOS) {
        for (var attempt = 0; attempt < 5; attempt++) {
          final apnsToken = await _messaging.getAPNSToken();
          if (apnsToken != null && apnsToken.isNotEmpty) break;
          await Future<void>.delayed(const Duration(seconds: 2));
        }
      }

      // Backend currently sends notifications using Message.token.
      const limit = Duration(seconds: 15);
      // ignore: deprecated_member_use
      final token = await _messaging.getToken().timeout(limit);
      if (token != null && token.isNotEmpty) await _registerToken(token, uid);
    } catch (error) {
      debugPrint('Huzur FCM token registration deferred: ${error.runtimeType}');
    }
  }

  Future<void> _registerToken(String token, String uid) async {
    if (_registeredUid != uid ||
        AppStartupService.currentUid != uid ||
        token.isEmpty) {
      return;
    }

    final platform = !kIsWeb && Platform.isIOS ? 'ios' : 'android';
    try {
      await _api.registerFcmToken(
          token: token, platform: platform, expectedUid: uid);
    } catch (error) {
      // A later token refresh or sign-in retries registration. Never block app use.
      debugPrint('Huzur FCM token sync failed: ${error.runtimeType}');
    }
  }

  Future<void> _showForegroundMessage(RemoteMessage message) async {
    if (_registeredUid == null ||
        AppStartupService.currentUid != _registeredUid) {
      return;
    }
    if (message.data['type'] != 'dua_amin_milestone') return;

    final title = message.notification?.title ?? 'Huzur';
    final body = message.notification?.body ?? '';
    if (body.trim().isEmpty) return;

    final stableKey = message.data['notification_id']?.toString() ??
        '${message.data['post_id'] ?? 'dua'}-${message.data['milestone'] ?? ''}';

    await NotificationAndWidgetService.instance.showCommunityNotification(
      id: _stableNotificationId(stableKey),
      title: title,
      body: body,
      payload: stableKey,
    );
  }

  int _stableNotificationId(String value) {
    var hash = 0x811c9dc5;
    for (final unit in value.codeUnits) {
      hash ^= unit;
      hash = (hash * 0x01000193) & 0x7fffffff;
    }
    return 300000 + (hash % 500000);
  }

  Future<void> dispose() async {
    await _authSubscription?.cancel();
    await _tokenSubscription?.cancel();
    await _messageSubscription?.cancel();
    _registeredUid = null;
    _initialized = false;
  }
}
