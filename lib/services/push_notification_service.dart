// lib/services/push_notification_service.dart
// Firebase Cloud Messaging — Axion Track
// Project: fleetos-push  |  Sender: 553634347311
import 'dart:async';

import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:shared_preferences/shared_preferences.dart';

// ── Background handler — must be a top-level function ───────────
@pragma('vm:entry-point')
Future<void> _firebaseMessagingBackgroundHandler(RemoteMessage message) async {
  debugPrint('[FCM] Background message: ${message.messageId}');
  debugPrint('[FCM] Type: ${message.data['type']} | Alarm: ${message.data['alarm']}');
  // Firebase already shows the system notification from the server payload.
  // Nothing extra needed here unless you want to update local state.
}

// Alarm subtype → human-readable description
const _alarmLabels = {
  'powerCut':      '🔌 Power Cut — external power disconnected',
  'powerOff':      '🔌 External power turned off',
  'tampering':     '🛡️ Tracker tamper detected',
  'removeAlarm':   '🛡️ Device removed from vehicle',
  'gpsAntennaCut': '📡 GPS antenna cable cut',
  'jamming':       '📵 GPS/GSM jamming detected',
  'sos':           '🆘 SOS emergency button pressed',
  'vibration':     '📳 Vibration/shock detected',
  'lowBattery':    '🔋 Internal battery critically low',
  'accident':      '💥 Accident impact detected',
  'hardBraking':   '🛑 Hard braking event',
  'overspeed':     '⚡ Overspeed alarm',
  'general':       '🚨 General alarm',
};

const _eventLabels = {
  'deviceOverspeed': '⚡ Overspeed Alert',
  'deviceOffline':   '❌ Device Offline',
  'deviceOnline':    '✅ Device Online',
  'geofenceEnter':   '📍 Geofence Entry',
  'geofenceExit':    '🚪 Geofence Exit',
  'ignitionOn':      '🔑 Ignition ON',
  'ignitionOff':     '🔒 Ignition OFF',
  'alarm':           '🚨 Alarm',
  'lowBattery':      '🔋 Low Battery',
  'maintenance':     '🔧 Maintenance Due',
};

class PushNotificationService {
  /// True on the platforms firebase_messaging actually implements.
  ///
  /// On Windows/Linux there is no native FCM plugin, and touching
  /// [FirebaseMessaging] throws (no `[DEFAULT]` FirebaseApp is ever created
  /// there), so every entry point below is gated on this. Same list as the
  /// Firebase guard in main.dart.
  static bool get isSupported =>
      defaultTargetPlatform == TargetPlatform.android ||
      defaultTargetPlatform == TargetPlatform.iOS ||
      defaultTargetPlatform == TargetPlatform.macOS;

  // `late` so the lookup of FirebaseMessaging.instance is deferred until
  // something actually calls it. An ordinary `final` would evaluate in the
  // field initialiser — i.e. in the constructor — and throw on a desktop
  // build even when every method below is a no-op.
  late final FirebaseMessaging _fcm = FirebaseMessaging.instance;

  /// Local notification plugin, used to surface FCM messages while the app
  /// is in the foreground (the OS only auto-displays background/terminated
  /// notifications). Also owns the Android 13+ POST_NOTIFICATIONS prompt and
  /// the notification channels.
  final FlutterLocalNotificationsPlugin _local =
      FlutterLocalNotificationsPlugin();

  /// Channels, by importance. 'critical' is high-importance so an alarm
  /// (power cut, tampering, SOS) still buzzes while the phone is idle.
  static const _channelId = 'axion_general';
  static const _channelCriticalId = 'axion_critical';
  static const _channelCriticalName = 'Critical alarms';
  static const _channelGeneralName = 'Fleet events';

  static const _detailsGeneral = AndroidNotificationDetails(
    _channelId,
    _channelGeneralName,
    importance: Importance.defaultImportance,
    priority: Priority.defaultPriority,
  );

  static const _detailsCritical = AndroidNotificationDetails(
    _channelCriticalId,
    _channelCriticalName,
    importance: Importance.max,
    priority: Priority.max,
    category: AndroidNotificationCategory.alarm,
    fullScreenIntent: true,
  );

  /// Types/subtypes that must use the high-importance channel.
  static const _criticalKeys = <String>{
    'alarm',
    'powerCut',
    'powerOff',
    'tampering',
    'removeAlarm',
    'gpsAntennaCut',
    'jamming',
    'sos',
    'accident',
  };

  /// getInitialMessage() stays readable on every initialize() (login retries,
  /// re-login), but only the first read of the message that *launched* this
  /// process matters — otherwise a second login replays the same navigation.
  static bool _initialMessageConsumed = false;

  // ── Register background handler (call once at app start) ─────
  static void initializeBackgroundHandler() {
    if (!isSupported) return;
    FirebaseMessaging.onBackgroundMessage(_firebaseMessagingBackgroundHandler);
  }

  // ── Full init — call after login ─────────────────────────────
  /// [onTap] receives the `data` payload of a notification the user TAPPED —
  /// both when that re-opens a backgrounded app and when it cold-starts a
  /// killed one. The OS drawing the tray notification needs nothing from us;
  /// this is only for what happens after the tap.
  Future<void> initialize({
    bool Function(String type)? shouldPush,
    void Function(Map<String, dynamic> data)? onTap,
  }) async {
    if (!isSupported) {
      debugPrint('[FCM] Unsupported platform - push setup skipped.');
      return;
    }
    // 1. Request permissions (Android 13+, iOS)
    final settings = await _fcm.requestPermission(
      alert:         true,
      announcement:  false,
      badge:         true,
      carPlay:       false,
      criticalAlert: true,
      provisional:   false,
      sound:         true,
    );
    debugPrint('[FCM] Permission: ${settings.authorizationStatus}');

    // 1b. Local notifications. Required for foreground display (the OS only
    // auto-displays background/terminated notifications) and it owns the
    // Android 13+ POST_NOTIFICATIONS runtime prompt + the channels.
    await initializeLocalNotifications();

    // 2. Foreground message handler — data-only messages are logged here;
    //    the notification itself is shown by the OS. Note: the backend
    //    doesn't send any FCM messages yet (no server-side push pipeline),
    //    so this currently only fires for messages sent by other means
    //    (e.g. manual testing via the Firebase console) until that's built.
    FirebaseMessaging.onMessage.listen((RemoteMessage message) {
      final type  = message.data['type']  ?? '';
      final sub   = message.data['alarm'] ?? '';
      final dev   = message.data['deviceName'] ?? message.data['deviceId'] ?? '';
      final label = type == 'alarm' && sub.isNotEmpty
          ? (_alarmLabels[sub] ?? '🚨 Alarm: $sub')
          : (_eventLabels[type] ?? type);
      debugPrint('[FCM] Foreground: $label | Device: $dev');

      if (message.notification != null) {
        debugPrint('[FCM] Notification: ${message.notification?.title} — ${message.notification?.body}');
      }

      // Post it locally so a foreground message is actually visible. The OS
      // only draws the tray notification for background/terminated pushes,
      // so without this an alert arriving while the app is open is silent.
      if (shouldPush == null || shouldPush(type)) {
        unawaited(_postForegroundNotification(message, label, dev, type, sub));
      }
    });

    // 3. Notification taps — re-opening a backgrounded app, or cold-starting
    //    a killed one. The OS draws the tray notification without us; this is
    //    only for what happens after the user taps it.
    listenNotificationTap(onTap);
    if (!_initialMessageConsumed) {
      _initialMessageConsumed = true;
      final initial = await _fcm.getInitialMessage();
      if (initial != null) {
        debugPrint('[FCM] Launched from a notification: ${initial.data}');
        _tapHandler?.call(Map<String, dynamic>.from(initial.data));
      }
    }

    // 4. iOS: show notifications even when app is in foreground
    await _fcm.setForegroundNotificationPresentationOptions(
      alert: true,
      badge: true,
      sound: true,
    );
  }

  // ─────────────────── Local notifications ────────────────────────────────────────────────────────

  /// Initialises the local-notification plugin, creates the two channels and
  /// (on Android 13+) prompts for POST_NOTIFICATIONS.
  ///
  /// Safe to call on any platform and never throws: a failure here must not
  /// take down login, so it degrades to "no local notifications".
  Future<void> initializeLocalNotifications() async {
    if (!isSupported) return;
    try {
      const android = AndroidInitializationSettings('@mipmap/ic_launcher');
      const darwin = DarwinInitializationSettings(
        requestAlertPermission: true,
        requestBadgePermission: true,
        requestSoundPermission: true,
      );
      await _local.initialize(
        const InitializationSettings(
          android: android,
          iOS: darwin,
          macOS: darwin,
        ),
      );

      final plugin = _local
          .resolvePlatformSpecificImplementation<
              AndroidFlutterLocalNotificationsPlugin>();

      if (plugin != null) {
        // The channels MUST exist before the first show(), otherwise Android
        // silently drops the notification.
        await plugin.createNotificationChannel(const AndroidNotificationChannel(
          _channelId,
          _channelGeneralName,
          importance: Importance.defaultImportance,
        ));
        await plugin.createNotificationChannel(const AndroidNotificationChannel(
          _channelCriticalId,
          _channelCriticalName,
          importance: Importance.max,
        ));
        await plugin.requestNotificationsPermission();
      }
    } catch (e) {
      debugPrint('[FCM] Local notification init failed: $e');
    }
  }

  /// Posts a foreground FCM message through the local plugin.
  ///
  /// `type`/`sub` pick the channel: anything in [_criticalKeys] (or an alarm
  /// subtype that is itself critical) uses the high-importance channel so it
  /// is heads-up instead of silently landing in the tray.
  Future<void> _postForegroundNotification(
    RemoteMessage message,
    String label,
    String device,
    String type,
    String alarmSubtype,
  ) async {
    try {
      final title = message.notification?.title ??
          (label.isEmpty ? 'Axion Track' : label);
      final body = message.notification?.body ??
          (device.isEmpty ? 'New fleet event' : device);
      final critical = type == 'alarm' || _criticalKeys.contains(alarmSubtype);
      final details = critical ? _detailsCritical : _detailsGeneral;

      // Deterministic id from the message id so a redelivery replaces the
      // existing notification instead of stacking duplicates.
      final id = (message.messageId ?? title).hashCode & 0x7fffffff;

      await _local.show(
        id,
        title,
        body,
        NotificationDetails(
          android: details,
          iOS: const DarwinNotificationDetails(
            presentAlert: true,
            presentBadge: true,
            presentSound: true,
          ),
        ),
        payload: message.messageId,
      );
    } catch (e) {
      debugPrint('[FCM] Failed to post foreground notification: $e');
    }
  }

  // ── Get + store FCM token ────────────────────────────────────
  Future<String?> getToken() async {
    if (!isSupported) return null;
    try {
      final token = await _fcm.getToken();
      if (token != null) {
        debugPrint('[FCM] Token: ${token.substring(0, 20)}…');
        // Persist locally
        final prefs = await SharedPreferences.getInstance();
        await prefs.setString('fcm_token', token);
      }
      return token;
    } catch (e) {
      debugPrint('[FCM] getToken error: $e');
      return null;
    }
  }

  // ── Token refresh ────────────────────────────────────────────
  // Always persists the refreshed token locally, then hands it to the latest
  // `onRefresh` handler. The app uses that to re-register with the server — a
  // rotated token that never gets re-sent simply stops receiving pushes.
  //
  // Subscribes at most once per app run: `FirebaseMessaging.onTokenRefresh` is
  // a singleton stream and setup re-runs on every (re)login, so a naive listen
  // would stack duplicate subscriptions. A later call just swaps in the newer
  // handler.
  static StreamSubscription<String>? _tokenRefreshSub;
  static Future<void> Function(String)? _tokenRefreshHandler;

  void listenTokenRefresh([Future<void> Function(String)? onRefresh]) {
    if (!isSupported) return;
    if (onRefresh != null) _tokenRefreshHandler = onRefresh;
    if (_tokenRefreshSub != null) return;
    _tokenRefreshSub = _fcm.onTokenRefresh.listen((newToken) async {
      debugPrint('[FCM] Token refreshed');
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('fcm_token', newToken);
      final handler = _tokenRefreshHandler;
      if (handler != null) await handler(newToken);
    });
  }

  // ── Notification taps ────────────────────────────────────────
  //
  // `FirebaseMessaging.onMessageOpenedApp` is a singleton stream and setup
  // re-runs on every (re)login, so — exactly like [listenTokenRefresh] — the
  // subscription is taken at most once per app run and a later call only swaps
  // in the newer handler. A naive listen() would stack one listener per login.
  static StreamSubscription<RemoteMessage>? _tapSub;
  static void Function(Map<String, dynamic> data)? _tapHandler;

  void listenNotificationTap([void Function(Map<String, dynamic> data)? onTap]) {
    if (!isSupported) return;
    if (onTap != null) _tapHandler = onTap;
    if (_tapSub != null) return;
    _tapSub =
        FirebaseMessaging.onMessageOpenedApp.listen((RemoteMessage message) {
      debugPrint('[FCM] App opened from background by: ${message.data}');
      _tapHandler?.call(Map<String, dynamic>.from(message.data));
    });
  }

  // ── Get stored token without network call ───────────────────
  static Future<String?> getStoredToken() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString('fcm_token');
  }

  // ── Delete the FCM token (call on logout) ───────────────────
  // Invalidates the token FCM assigned to this device so the next signed-in
  // user doesn't inherit pushes addressed to the previous account, then drops
  // the locally-stored copy. Best-effort: a failure here must not block logout.
  static Future<void> deleteToken() async {
    if (!isSupported) return;
    try {
      await FirebaseMessaging.instance.deleteToken();
    } catch (e) {
      debugPrint('[FCM] deleteToken error: $e');
    }
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove('fcm_token');
  }

  // ── Check if permission was granted ─────────────────────────
  Future<bool> hasPermission() async {
    if (!isSupported) return false;
    final s = await _fcm.getNotificationSettings();
    return s.authorizationStatus == AuthorizationStatus.authorized ||
           s.authorizationStatus == AuthorizationStatus.provisional;
  }
}
