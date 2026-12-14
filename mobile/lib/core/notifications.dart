import 'dart:async';

import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import 'realtime.dart';
import 'session.dart';

/// One message in the inbox (the bell).
class AppNotification {
  final String id, kind, title, body;
  final String? orderId;
  final DateTime createdAt;
  bool read;

  AppNotification(Map<String, dynamic> j)
      : id = j['id'],
        kind = j['kind'],
        title = j['title'],
        body = j['body'],
        orderId = j['orderId'],
        createdAt = DateTime.parse(j['createdAt']).toLocal(),
        read = j['read'] ?? false;
}

/// Everything about notifications on the phone:
///  * the unread count for the bell, and the inbox list,
///  * a live stream of new ones while the app is open ([incoming], shown as a banner),
///  * push through Firebase Cloud Messaging when the app is closed (Android, once
///    `android/app/google-services.json` is in place; see docs/FIREBASE.md).
class Notifications extends ChangeNotifier {
  final Session session;
  final Realtime realtime;

  Notifications(this.session, this.realtime) {
    _sub = realtime.notifications.listen(_onLive);
    session.addListener(_onSession);
    session.beforeLogout = _unregisterDevice;
    _onSession();
  }

  /// Set by the app: what to do when a notification is tapped (open its order).
  void Function(AppNotification n)? onOpen;

  int unread = 0;
  List<AppNotification> items = [];
  bool loading = false;

  /// True once Firebase is set up and this phone is registered for push.
  bool pushReady = false;
  String? _pushToken;

  final _incoming = StreamController<AppNotification>.broadcast();
  Stream<AppNotification> get incoming => _incoming.stream;

  StreamSubscription? _sub;
  String? _userId;

  void _onSession() {
    final id = session.user?.id;
    if (id == _userId) return;
    _userId = id;
    unread = 0;
    items = [];
    notifyListeners();
    if (id != null) {
      refreshCount();
      _setUpPush();
    }
  }

  void _onLive(Map<String, dynamic> json) {
    final n = AppNotification(json);
    if (items.any((x) => x.id == n.id)) return;
    items.insert(0, n);
    unread++;
    notifyListeners();
    _incoming.add(n);
  }

  Future<void> refreshCount() async {
    try {
      final r = await session.get('/api/notifications/unread-count');
      unread = r['count'] as int;
      notifyListeners();
    } catch (_) {/* offline: keep the old number */}
  }

  Future<void> load() async {
    loading = true;
    notifyListeners();
    try {
      final r = await session.get('/api/notifications', {'pageSize': 50});
      items = (r['items'] as List)
          .map((e) => AppNotification(Map<String, dynamic>.from(e)))
          .toList();
      unread = items.where((n) => !n.read).length;
    } finally {
      loading = false;
      notifyListeners();
    }
  }

  Future<void> markRead(AppNotification n) async {
    if (n.read) return;
    n.read = true;
    unread = (unread - 1).clamp(0, 1 << 30);
    notifyListeners();
    await session.post('/api/notifications/${n.id}/read').catchError((_) => null);
  }

  Future<void> markAllRead() async {
    for (final n in items) {
      n.read = true;
    }
    unread = 0;
    notifyListeners();
    await session.post('/api/notifications/read-all').catchError((_) => null);
  }

  void open(AppNotification n) {
    markRead(n);
    onOpen?.call(n);
  }

  /// Sends yourself a test notification. Returns a short message for a snackbar.
  Future<String> sendTest() async {
    final r = await session.post('/api/notifications/test');
    if (r['pushEnabled'] != true) {
      return 'Sent. Push is off on the server (Firebase not set up), so it only shows inside the app.';
    }
    if ((r['devices'] as int) == 0) {
      return 'Sent, but this phone is not registered for push yet.';
    }
    return 'Sent. Close the app to see it arrive as a push notification.';
  }

  // ───────────── Push (Firebase Cloud Messaging) ─────────────

  Future<void> _setUpPush() async {
    // Push is Android-only here (iOS needs an Apple developer account; web needs extra setup).
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return;
    try {
      if (Firebase.apps.isEmpty) await Firebase.initializeApp();
    } catch (e) {
      // No google-services.json in the build: push is simply off.
      debugPrint('Push notifications are off: $e');
      return;
    }
    try {
      final fcm = FirebaseMessaging.instance;
      // Android 13+ asks the user once ("Allow Ojas to send you notifications?").
      await fcm.requestPermission();
      final token = await fcm.getToken();
      if (token != null) await _registerDevice(token);
      fcm.onTokenRefresh.listen(_registerDevice);

      // Tapping a push opens the app: go to the order it is about.
      FirebaseMessaging.onMessageOpenedApp.listen(_openFromPush);
      final first = await fcm.getInitialMessage();
      if (first != null) _openFromPush(first);
      // While the app is open the live banner already shows it, so foreground pushes are ignored.
    } catch (e) {
      debugPrint('Could not register for push: $e');
    }
  }

  Future<void> _registerDevice(String token) async {
    if (!session.isLoggedIn) return;
    _pushToken = token;
    await session.put('/api/notifications/devices', {'token': token, 'platform': 'android'});
    pushReady = true;
    notifyListeners();
  }

  /// Called by Session right before sign-out, while the user's token is still valid.
  Future<void> _unregisterDevice() async {
    final token = _pushToken;
    if (token == null) return;
    pushReady = false;
    await session
        .post('/api/notifications/devices/unregister', {'token': token})
        .timeout(const Duration(seconds: 4))
        .catchError((_) => null);
  }

  void _openFromPush(RemoteMessage m) {
    final d = m.data;
    final n = AppNotification({
      'id': d['notificationId'] ?? '',
      'kind': d['kind'] ?? '',
      'title': m.notification?.title ?? '',
      'body': m.notification?.body ?? '',
      'orderId': (d['orderId'] as String?)?.isEmpty ?? true ? null : d['orderId'],
      'createdAt': DateTime.now().toUtc().toIso8601String(),
      'read': false,
    });
    if (n.id.isNotEmpty) {
      session.post('/api/notifications/${n.id}/read').catchError((_) => null);
      refreshCount();
    }
    // Wait a moment so the home screen for the role is built before opening the order on top.
    Future.delayed(const Duration(milliseconds: 600), () => onOpen?.call(n));
  }

  @override
  void dispose() {
    _sub?.cancel();
    session.removeListener(_onSession);
    if (session.beforeLogout == _unregisterDevice) session.beforeLogout = null;
    super.dispose();
  }
}

/// Picks an icon for a notification kind.
IconData notificationIcon(String kind) => switch (kind) {
      'order.new' => Icons.notifications_active_rounded,
      'order.accepted' => Icons.check_circle_rounded,
      'order.rider' || 'delivery.available' => Icons.delivery_dining_rounded,
      'delivery.ready' => Icons.inventory_2_rounded,
      'order.out' => Icons.rocket_launch_rounded,
      'order.delivered' => Icons.celebration_rounded,
      'order.cancelled' || 'delivery.cancelled' => Icons.cancel_rounded,
      _ => Icons.notifications_rounded,
    };
