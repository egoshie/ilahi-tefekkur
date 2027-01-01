import 'dart:async';
import 'dart:io' show Platform;

import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';

import 'huzur_api_service.dart';
import 'app_startup_service.dart';
import 'notification_service.dart';
import 'community_link.dart';

/// Registers the signed-in device with Huzur API and displays in-app FCM alerts.
class CommunityPushService {
  CommunityPushService._();

  static final CommunityPushService instance = CommunityPushService._();

  final FirebaseMessaging _messaging = FirebaseMessaging.instance;
  final HuzurApiService _api = HuzurApiService();
  StreamSubscription<User?>? _authSubscription;
  StreamSubscription<String>? _tokenSubscription;
  StreamSubscription<RemoteMessage>? _messageSubscription;
  StreamSubscription<RemoteMessage>? _opened;
  String? _lastToken;
  int _session = 0;
  Future<void> _writes = Future<void>.value();
  bool _initialized = false;
  void _languageChanged() {
    final uid = _registeredUid;
    if (uid != null) unawaited(_registerCurrentToken(uid));
  }

  Future<void> _initial() async {
    try {
      final message = await _messaging
          .getInitialMessage()
          .timeout(const Duration(seconds: 10));
      if (_initialized && message != null) CommunityLink.remote(message.data);
    } catch (e) {
      _onError(e);
    }
  }

  String? _registeredUid;

  Future<void> retireToken(String uid) async {
    if (!_initialized || AppStartupService.currentUid != uid) return;
    _registeredUid = null;
    _session++;
    final token = _lastToken;
    _lastToken = null;
    if (Platform.isIOS && token != null) {
      try {
        await _writes.timeout(const Duration(seconds: 4));
      } catch (_) {}
      try {
        await _api
            .retireCommunityToken(uid, token)
            .timeout(const Duration(seconds: 5));
      } catch (e) {
        _onError(e);
      }
    }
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
    if (Platform.isIOS) {
      CommunityLink.language.addListener(_languageChanged);
      _opened = FirebaseMessaging.onMessageOpenedApp.listen(
          (message) => CommunityLink.remote(message.data),
          onError: _onError);
      unawaited(_initial());
    }

    _messageSubscription = FirebaseMessaging.onMessage.listen((message) {
      unawaited(_showForegroundMessage(message).catchError(_onError));
    }, onError: _onError);

    // Legacy FCM tokens are required by the current backend.
    // ignore: deprecated_member_use
    _tokenSubscription = _messaging.onTokenRefresh.listen((token) {
      final uid = _registeredUid;
      if (uid != null) unawaited(_registerToken(token, uid));
    }, onError: _onError);

    _authSubscription = AppStartupService.authChanges().listen((user) {
      final uid = AppStartupService.accountUid(user);
      _session++;
      _registeredUid = null;
      if (uid != null) unawaited(_requestPermissionAndRegister(uid));
    }, onError: _onError);
    // authStateChanges also emits the restored account at startup.
  }

  Future<void> _requestPermissionAndRegister(String uid) async {
    if (AppStartupService.currentUid != uid) return;
    final session = _session;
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

      if (session != _session ||
          !granted ||
          !_initialized ||
          AppStartupService.currentUid != uid) {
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

  Future<void> _registerToken(String token, String uid) {
    final session = _session;
    if (_registeredUid != uid ||
        token.isEmpty ||
        AppStartupService.currentUid != uid) {
      return Future.value();
    }
    _lastToken = token;
    _writes = _writes.then((_) async {
      if (session != _session ||
          _registeredUid != uid ||
          AppStartupService.currentUid != uid ||
          _lastToken != token) {
        return;
      }
      final ios = !kIsWeb && Platform.isIOS;
      try {
        await _api.registerFcmToken(
            token: token,
            platform: ios ? 'ios' : 'android',
            expectedUid: uid,
            language: ios ? CommunityLink.language.value : null);
      } catch (e) {
        _onError(e);
      }
    });
    return _writes;
  }

  Future<void> _showForegroundMessage(RemoteMessage message) async {
    if (_registeredUid == null ||
        AppStartupService.currentUid != _registeredUid) {
      return;
    }
    final event = CommunityLink.event(message.data);
    if (message.data['type'] != 'dua_amin_milestone' && event == null) return;
    if (event != null) {
      final uid = _registeredUid!;
      final session = _session;
      final result = await _api.notificationPrayer(uid, event);
      if (session != _session ||
          AppStartupService.currentUid != uid ||
          result['posts'] is! List ||
          (result['posts'] as List).isEmpty) {
        return;
      }
    }

    final title = message.notification?.title ?? 'Huzur';
    final body = message.notification?.body ?? '';
    if (body.trim().isEmpty) return;

    final stableKey = event ??
        message.data['notification_id']?.toString() ??
        '${message.data['post_id'] ?? 'dua'}-${message.data['milestone'] ?? ''}';

    await NotificationAndWidgetService.instance.showCommunityNotification(
      id: _stableNotificationId(stableKey),
      title: title,
      body: body,
      payload: event == null ? stableKey : 'community:$event',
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
    _session++;
    CommunityLink.language.removeListener(_languageChanged);
    await _opened?.cancel();
    await _authSubscription?.cancel();
    await _tokenSubscription?.cancel();
    await _messageSubscription?.cancel();
    _registeredUid = null;
    _initialized = false;
  }
}
