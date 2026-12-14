import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:signalr_netcore/signalr_client.dart';

import 'config.dart';
import 'session.dart';

class OrderEvent {
  final String orderId, orderNumber, status, storeId, customerId;
  final String? riderId;
  OrderEvent(Map<String, dynamic> j)
      : orderId = j['orderId'],
        orderNumber = j['orderNumber'],
        status = j['status'],
        storeId = j['storeId'],
        customerId = j['customerId'],
        riderId = j['riderId'];
}

class RiderLocation {
  final String orderId;
  final double latitude, longitude;
  RiderLocation(Map<String, dynamic> j)
      : orderId = j['orderId'],
        latitude = (j['latitude'] as num).toDouble(),
        longitude = (j['longitude'] as num).toDouble();
}

/// One SignalR connection to /hubs/orders. The server picks which events this user gets from their roles;
/// screens listen to [orders] / [riderLocations] and refetch what they show.
class Realtime extends ChangeNotifier {
  final Session session;
  Realtime(this.session) {
    session.addListener(_onSession);
    _onSession();
  }

  HubConnection? _hub;
  bool connected = false;
  final _orders = StreamController<OrderEvent>.broadcast();
  final _locations = StreamController<RiderLocation>.broadcast();
  final _notifications = StreamController<Map<String, dynamic>>.broadcast();
  final Set<String> _joined = {};
  String? _userId;

  Stream<OrderEvent> get orders => _orders.stream;
  Stream<RiderLocation> get riderLocations => _locations.stream;

  /// New notifications for the signed-in user (raw JSON; see AppNotification).
  Stream<Map<String, dynamic>> get notifications => _notifications.stream;

  void _onSession() {
    final id = session.user?.id;
    if (id == _userId) return;
    _userId = id;
    _stop();
    if (id != null) _start();
  }

  Future<void> _start() async {
    final hub = HubConnectionBuilder()
        .withUrl('${AppConfig.apiBaseUrl}/hubs/orders',
            options: HttpConnectionOptions(
                accessTokenFactory: () async => session.accessToken ?? ''))
        .withAutomaticReconnect(
            retryDelays: [0, 2000, 5000, 10000, 30000]).build();
    _hub = hub;

    hub.on('orderUpdated', (args) {
      if (args != null && args.isNotEmpty)
        _orders.add(OrderEvent(Map<String, dynamic>.from(args.first as Map)));
    });
    hub.on('riderLocation', (args) {
      if (args != null && args.isNotEmpty)
        _locations
            .add(RiderLocation(Map<String, dynamic>.from(args.first as Map)));
    });
    hub.on('notification', (args) {
      if (args != null && args.isNotEmpty)
        _notifications.add(Map<String, dynamic>.from(args.first as Map));
    });
    hub.onreconnecting(({error}) => _setConnected(false));
    hub.onreconnected(({connectionId}) async {
      _setConnected(true);
      for (final id in _joined) {
        await hub.invoke('JoinOrder', args: [id]).catchError((_) => null);
      }
    });
    hub.onclose(({error}) => _setConnected(false));

    try {
      await hub.start();
      _setConnected(true);
      for (final id in _joined) {
        await hub.invoke('JoinOrder', args: [id]).catchError((_) => null);
      }
    } catch (_) {
      // The API might be asleep (Render free plan): try again shortly.
      _hub = null;
      Future.delayed(const Duration(seconds: 10), () {
        if (_userId != null && _hub == null) _start();
      });
    }
  }

  void _stop() {
    _joined.clear();
    _hub?.stop();
    _hub = null;
    _setConnected(false);
  }

  void _setConnected(bool v) {
    connected = v;
    notifyListeners();
  }

  Future<void> joinOrder(String orderId) async {
    _joined.add(orderId);
    if (_hub?.state == HubConnectionState.Connected) {
      await _hub!.invoke('JoinOrder', args: [orderId]).catchError((_) => null);
    }
  }

  Future<void> leaveOrder(String orderId) async {
    _joined.remove(orderId);
    if (_hub?.state == HubConnectionState.Connected) {
      await _hub!.invoke('LeaveOrder', args: [orderId]).catchError((_) => null);
    }
  }

  @override
  void dispose() {
    session.removeListener(_onSession);
    _stop();
    super.dispose();
  }
}
