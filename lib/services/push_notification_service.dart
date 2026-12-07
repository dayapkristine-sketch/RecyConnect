import 'dart:async';
import 'dart:convert';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';

import 'firebase_service.dart';
import '../utils/friendly_error.dart';

class PushNotificationService {
  PushNotificationService._();

  static const _channel = AndroidNotificationChannel(
    'recyconnect_notifications',
    'RecyConnect notifications',
    description: 'Updates about posts, offers, and messages.',
    importance: Importance.high,
  );
  static final _messaging = FirebaseMessaging.instance;
  static final _localNotifications = FlutterLocalNotificationsPlugin();
  static StreamSubscription<RemoteMessage>? _foregroundSubscription;
  static StreamSubscription<String>? _tokenSubscription;
  static String? _currentUid;
  static String? _currentToken;
  static bool _initialized = false;

  static Future<String?> startForUser(String uid) async {
    if (defaultTargetPlatform != TargetPlatform.android) return null;
    try {
      await _initialize();
      if (_currentUid == uid && _currentToken != null) return null;
      if (_currentUid != null) {
        final cleanupError = await stopForCurrentUser();
        if (cleanupError != null) return cleanupError;
      }

      final permission = await _messaging.requestPermission(
        alert: true,
        badge: true,
        sound: true,
      );
      if (permission.authorizationStatus == AuthorizationStatus.denied) {
        return 'Push notifications are disabled. You can enable them in Android settings.';
      }

      // The callable sender needs an FCM registration token, not a Firebase
      // Installation ID.
      // ignore: deprecated_member_use
      final token = await _messaging.getToken();
      if (token == null || token.isEmpty) {
        return 'Android did not provide a push notification token.';
      }
      await _saveToken(uid, token);
      _currentUid = uid;
      _currentToken = token;
      // ignore: deprecated_member_use
      _tokenSubscription = _messaging.onTokenRefresh.listen(
        (newToken) => unawaited(_refreshToken(uid, newToken)),
        onError: (Object error) {
          debugPrint('FCM token refresh failed: $error');
        },
      );
      return null;
    } catch (error) {
      debugPrint('Push notifications failed: $error');
      return 'Could not enable push notifications: ${friendlyError(error)}';
    }
  }

  static Future<void> _initialize() async {
    if (_initialized) return;
    await _localNotifications.initialize(
      const InitializationSettings(
        android: AndroidInitializationSettings('@mipmap/ic_launcher'),
      ),
    );
    final android = _localNotifications
        .resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin
        >();
    await android?.createNotificationChannel(_channel);
    _foregroundSubscription = FirebaseMessaging.onMessage.listen(
      _showForegroundNotification,
      onError: (Object error) {
        debugPrint('Foreground FCM listener failed: $error');
      },
    );
    _initialized = true;
  }

  static Future<void> _showForegroundNotification(RemoteMessage message) async {
    try {
      await _localNotifications.show(
        message.messageId?.hashCode ?? DateTime.now().millisecondsSinceEpoch,
        'RecyConnect update',
        'You have a new update. Open RecyConnect to view it.',
        const NotificationDetails(
          android: AndroidNotificationDetails(
            'recyconnect_notifications',
            'RecyConnect notifications',
            channelDescription: 'Updates about posts, offers, and messages.',
            importance: Importance.high,
            priority: Priority.high,
          ),
        ),
      );
    } catch (error) {
      debugPrint('Could not display a foreground notification: $error');
    }
  }

  static Future<void> _updateToken(String uid, String token) async {
    final previousToken = _currentToken;
    await _saveToken(uid, token);
    _currentToken = token;
    if (previousToken != null && previousToken != token) {
      await _deviceReference(uid, previousToken).delete();
    }
  }

  static Future<void> _refreshToken(String uid, String token) async {
    try {
      await _updateToken(uid, token);
    } catch (error) {
      debugPrint('Could not update the FCM token: $error');
    }
  }

  static Future<void> _saveToken(String uid, String token) =>
      _deviceReference(uid, token).set({
        'token': token,
        'platform': 'android',
        'updatedAt': FieldValue.serverTimestamp(),
      });

  static DocumentReference<Map<String, dynamic>> _deviceReference(
    String uid,
    String token,
  ) {
    final tokenId = base64Url.encode(utf8.encode(token)).replaceAll('=', '');
    return FirebaseService.db
        .collection('users')
        .doc(uid)
        .collection('devices')
        .doc(tokenId);
  }

  static Future<String?> stopForCurrentUser() async {
    await _tokenSubscription?.cancel();
    _tokenSubscription = null;
    await _foregroundSubscription?.cancel();
    _foregroundSubscription = null;
    _initialized = false;
    final uid = _currentUid;
    final token = _currentToken;
    _currentUid = null;
    _currentToken = null;
    if (uid == null || token == null) return null;
    try {
      await _deviceReference(uid, token).delete();
      return null;
    } catch (error) {
      debugPrint('Could not unregister this device: $error');
      return 'Could not unregister this device for push notifications.';
    }
  }
}
