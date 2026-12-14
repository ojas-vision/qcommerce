import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/api.dart';
import '../../core/models.dart';
import '../../core/realtime.dart';
import '../shared/notifications_ui.dart';
import '../../core/session.dart';
import '../../ui/theme.dart';
import '../../ui/widgets.dart';
import '../shared/profile_screen.dart';

/// Rider home: on/off duty switch, the current delivery, and orders waiting for a rider.
class RiderHome extends StatefulWidget {
  const RiderHome({super.key});
  @override
  State<RiderHome> createState() => _RiderHomeState();
}

class _RiderHomeState extends State<RiderHome> {
  RiderStatusInfo? _status;
  List<OrderSummary> _available = [];
  StreamSubscription? _sub;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _load();
    _sub = context.read<Realtime>().orders.listen((_) => _load());
  }

  @override
  void dispose() {
    _sub?.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    final api = context.read<Api>();
    try {
      final status = await api.riderStatus();
      final available = status.isOnline && status.activeOrder == null
          ? await api.availableOrders()
          : <OrderSummary>[];
      if (mounted) {
        setState(() {
          _status = status;
          _available = available;
        });
      }
    } catch (e) {
      if (mounted) showError(context, e);
    }
  }

  Future<void> _toggle(bool online) async {
    setState(() => _busy = true);
    try {
      await context.read<Api>().setOnline(online);
      await _load();
    } catch (e) {
      if (mounted) showError(context, e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _claim(OrderSummary o) async {
    try {
      final order = await context.read<Api>().claim(o.id);
      if (!mounted) return;
      await Navigator.push(context,
          MaterialPageRoute(builder: (_) => DeliveryScreen(orderId: order.id)));
      _load();
    } catch (e) {
      if (mounted) showError(context, e);
      _load();
    }
  }

  @override
  Widget build(BuildContext context) {
    final session = context.watch<Session>();
    final s = _status;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Deliveries',
            style: TextStyle(fontWeight: FontWeight.w800)),
        actions: [
          RoleSwitcher(session: session),
          const NotificationBell(),
          IconButton(
              icon: const Icon(Icons.person_outline),
              onPressed: () => Navigator.push(context,
                  MaterialPageRoute(builder: (_) => const ProfileScreen()))),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: _load,
        child: s == null
            ? const Center(child: CircularProgressIndicator())
            : ListView(padding: const EdgeInsets.all(16), children: [
                Card(
                  color: s.isOnline ? Brand.success : Colors.white,
                  child: SwitchListTile(
                    value: s.isOnline,
                    onChanged: _busy ? null : _toggle,
                    activeColor: Brand.accent,
                    title: Text(
                        s.isOnline ? 'You are online' : 'You are offline',
                        style: TextStyle(
                            fontWeight: FontWeight.w800,
                            fontSize: 18,
                            color: s.isOnline ? Colors.white : Brand.ink)),
                    subtitle: Text(
                      '${s.deliveredToday} delivered today${session.user?.store != null ? ' · ${session.user!.store!.name}' : ''}',
                      style: TextStyle(
                          color: s.isOnline ? Colors.white70 : Brand.ink3),
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                if (s.activeOrder != null) ...[
                  const Text('Current delivery',
                      style:
                          TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
                  const SizedBox(height: 8),
                  _OrderCard(
                    order: s.activeOrder!,
                    action: 'Open',
                    onTap: () async {
                      await Navigator.push(
                          context,
                          MaterialPageRoute(
                              builder: (_) =>
                                  DeliveryScreen(orderId: s.activeOrder!.id)));
                      _load();
                    },
                  ),
                ] else if (!s.isOnline)
                  const Padding(
                    padding: EdgeInsets.only(top: 40),
                    child: Text('Go online to see orders near your store.',
                        textAlign: TextAlign.center,
                        style: TextStyle(color: Brand.ink3)),
                  )
                else ...[
                  Text('Orders waiting for a rider (${_available.length})',
                      style: const TextStyle(
                          fontWeight: FontWeight.w800, fontSize: 16)),
                  const SizedBox(height: 8),
                  if (_available.isEmpty)
                    const Padding(
                      padding: EdgeInsets.only(top: 30),
                      child: Text(
                          'No orders right now. New ones appear here instantly. 🛵',
                          textAlign: TextAlign.center,
                          style: TextStyle(color: Brand.ink3)),
                    ),
                  for (final o in _available)
                    Padding(
                        padding: const EdgeInsets.only(bottom: 10),
                        child: _OrderCard(
                            order: o,
                            action: 'Accept',
                            onTap: () => _claim(o))),
                ],
              ]),
      ),
    );
  }
}

class _OrderCard extends StatelessWidget {
  final OrderSummary order;
  final String action;
  final VoidCallback onTap;
  const _OrderCard(
      {required this.order, required this.action, required this.onTap});
  @override
  Widget build(BuildContext context) => Card(
        child: Padding(
          padding: const EdgeInsets.all(14),
          child:
              Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Text('#${order.orderNumber}',
                  style: const TextStyle(fontWeight: FontWeight.w800)),
              const Spacer(),
              StatusChip(order.status),
            ]),
            const SizedBox(height: 6),
            Text('🏬 ${order.storeName}'),
            Text('🏠 ${order.addressText}',
                maxLines: 2, overflow: TextOverflow.ellipsis),
            const SizedBox(height: 4),
            Text(
                '${order.itemCount} items · ${order.paymentMethod == 'CashOnDelivery' ? 'Collect ${rupees(order.total)} cash' : 'Prepaid'}',
                style: const TextStyle(
                    color: Brand.ink2, fontWeight: FontWeight.w600)),
            const SizedBox(height: 10),
            SizedBox(
                width: double.infinity,
                child: FilledButton(onPressed: onTap, child: Text(action))),
          ]),
        ),
      );
}

/// One delivery, step by step: go to store → pick up → ride (location shared live) → enter customer's code.
class DeliveryScreen extends StatefulWidget {
  final String orderId;
  const DeliveryScreen({super.key, required this.orderId});
  @override
  State<DeliveryScreen> createState() => _DeliveryScreenState();
}

class _DeliveryScreenState extends State<DeliveryScreen> {
  Order? _order;
  StreamSubscription? _sub;
  Timer? _ride;
  double _progress = 0;
  final _code = TextEditingController();
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _load();
    _sub = context
        .read<Realtime>()
        .orders
        .where((e) => e.orderId == widget.orderId)
        .listen((_) => _load());
  }

  @override
  void dispose() {
    _sub?.cancel();
    _ride?.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final o = await context.read<Api>().order(widget.orderId);
      if (mounted) setState(() => _order = o);
    } catch (e) {
      if (mounted) showError(context, e);
    }
  }

  Future<void> _run(Future<Order> Function() action) async {
    setState(() => _busy = true);
    try {
      final o = await action();
      if (mounted) setState(() => _order = o);
    } catch (e) {
      if (mounted) showError(context, e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// Demo stand-in for GPS: moves the rider from the store to the customer, posting the position every 2 s.
  /// On a real phone use the geolocator package and send Position updates instead.
  void _toggleRide() {
    if (_ride != null) {
      _ride!.cancel();
      setState(() => _ride = null);
      return;
    }
    final o = _order!;
    final api = context.read<Api>();
    setState(
        () => _ride = Timer.periodic(const Duration(seconds: 2), (t) async {
              _progress = (_progress + .1).clamp(0, 1);
              final lat = o.storeLatitude +
                  (o.deliveryLatitude - o.storeLatitude) * _progress;
              final lng = o.storeLongitude +
                  (o.deliveryLongitude - o.storeLongitude) * _progress;
              try {
                await api.sendLocation(lat, lng);
              } catch (_) {}
              if (_progress >= 1) {
                t.cancel();
                if (mounted) setState(() => _ride = null);
              } else if (mounted) {
                setState(() {});
              }
            }));
  }

  @override
  Widget build(BuildContext context) {
    final o = _order;
    final api = context.read<Api>();
    return Scaffold(
      appBar: AppBar(title: Text(o == null ? 'Delivery' : '#${o.orderNumber}')),
      body: o == null
          ? const Center(child: CircularProgressIndicator())
          : ListView(padding: const EdgeInsets.all(16), children: [
              Row(children: [
                StatusChip(o.status),
                const Spacer(),
                Text(
                    o.paymentMethod == 'CashOnDelivery'
                        ? 'Collect ${rupees(o.total)}'
                        : 'Prepaid',
                    style: const TextStyle(fontWeight: FontWeight.w800))
              ]),
              const SizedBox(height: 12),
              Card(
                child: Column(children: [
                  ListTile(
                      leading: const Text('🏬', style: TextStyle(fontSize: 24)),
                      title: Text(o.storeName),
                      subtitle: Text(o.storeAddress)),
                  const Divider(height: 1),
                  ListTile(
                    leading: const Text('🏠', style: TextStyle(fontSize: 24)),
                    title: Text(o.customer.display),
                    subtitle: Text('${o.addressText}\n📞 ${o.customer.phone}'),
                    isThreeLine: true,
                  ),
                ]),
              ),
              const SizedBox(height: 12),
              Card(
                child: ExpansionTile(
                  title: Text('${o.itemCount} items to collect'),
                  children: [
                    for (final i in o.items)
                      ListTile(
                          dense: true,
                          leading: IconTile(icon: i.icon, size: 32),
                          title: Text(i.productName),
                          trailing: Text('× ${i.quantity}',
                              style: const TextStyle(
                                  fontWeight: FontWeight.w800))),
                  ],
                ),
              ),
              const SizedBox(height: 20),
              ..._actions(o, api),
            ]),
    );
  }

  List<Widget> _actions(Order o, Api api) {
    switch (o.status) {
      case 'Accepted':
      case 'Packing':
        return [
          const Text('Head to the store. The order is being packed.',
              textAlign: TextAlign.center, style: TextStyle(color: Brand.ink2)),
          const SizedBox(height: 10),
          const FilledButton(
              onPressed: null,
              child: Text('Waiting for the store to finish packing')),
        ];
      case 'ReadyForPickup':
        return [
          FilledButton(
              onPressed: _busy ? null : () => _run(() => api.pickUp(o.id)),
              child: const Text('Picked up from store'))
        ];
      case 'OutForDelivery':
        return [
          OutlinedButton.icon(
            onPressed: _toggleRide,
            icon: Icon(_ride == null ? Icons.navigation_outlined : Icons.pause),
            label: Text(_ride == null
                ? (_progress >= 1
                    ? 'Arrived (simulated)'
                    : 'Start ride (simulate GPS)')
                : 'Riding… ${(_progress * 100).round()}%'),
          ),
          const SizedBox(height: 16),
          TextField(
            controller: _code,
            keyboardType: TextInputType.number,
            maxLength: 4,
            textAlign: TextAlign.center,
            style: const TextStyle(
                fontSize: 26, letterSpacing: 10, fontWeight: FontWeight.w800),
            decoration: const InputDecoration(
                labelText: 'Customer\'s 4-digit delivery code',
                counterText: ''),
          ),
          const SizedBox(height: 10),
          FilledButton(
            onPressed: _busy
                ? null
                : () => _run(() async {
                      final done = await api.deliver(o.id, _code.text.trim());
                      _ride?.cancel();
                      if (mounted) showInfo(context, 'Delivered! Great job.');
                      return done;
                    }),
            child: const Text('Mark delivered'),
          ),
        ];
      case 'Delivered':
        return [
          const Text('🎉 Delivered',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800)),
          const SizedBox(height: 12),
          FilledButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Back to orders')),
        ];
      default:
        return [
          Text('This order is ${statusLabels[o.status] ?? o.status}.',
              textAlign: TextAlign.center)
        ];
    }
  }
}
