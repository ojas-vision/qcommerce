import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/api.dart';
import '../../core/models.dart';
import '../../core/realtime.dart';
import '../../ui/theme.dart';
import '../../ui/widgets.dart';
import 'cart_screen.dart';

class OrdersScreen extends StatefulWidget {
  const OrdersScreen({super.key});
  @override
  State<OrdersScreen> createState() => _OrdersScreenState();
}

class _OrdersScreenState extends State<OrdersScreen> {
  List<OrderSummary>? _orders;
  StreamSubscription? _sub;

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
    try {
      final page = await context.read<Api>().myOrders();
      if (mounted) setState(() => _orders = page.items);
    } catch (e) {
      if (mounted) showError(context, e);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Your orders')),
      body: RefreshIndicator(
        onRefresh: _load,
        child: _orders == null
            ? const Center(child: CircularProgressIndicator())
            : _orders!.isEmpty
                ? const EmptyState(
                    emoji: '🧾',
                    title: 'No orders yet',
                    subtitle: 'Your first order is a few taps away.')
                : ListView.separated(
                    padding: const EdgeInsets.all(16),
                    itemCount: _orders!.length,
                    separatorBuilder: (_, __) => const SizedBox(height: 10),
                    itemBuilder: (_, i) {
                      final o = _orders![i];
                      return Card(
                        child: ListTile(
                          contentPadding: const EdgeInsets.symmetric(
                              horizontal: 14, vertical: 6),
                          title: Row(children: [
                            Text('#${o.orderNumber}',
                                style: const TextStyle(
                                    fontWeight: FontWeight.w800)),
                            const Spacer(),
                            StatusChip(o.status),
                          ]),
                          subtitle: Padding(
                            padding: const EdgeInsets.only(top: 4),
                            child: Text(
                                '${o.itemCount} items · ${rupees(o.total)} · ${timeLabel(o.createdAt)}'),
                          ),
                          onTap: () => Navigator.push(
                              context,
                              MaterialPageRoute(
                                  builder: (_) =>
                                      OrderTrackingScreen(orderId: o.id))),
                        ),
                      );
                    },
                  ),
      ),
    );
  }
}

/// Live order status: timeline, delivery code, rider and a simple position sketch. Updates over SignalR.
class OrderTrackingScreen extends StatefulWidget {
  final String orderId;
  const OrderTrackingScreen({super.key, required this.orderId});
  @override
  State<OrderTrackingScreen> createState() => _OrderTrackingScreenState();
}

class _OrderTrackingScreenState extends State<OrderTrackingScreen> {
  Order? _order;
  final _subs = <StreamSubscription>[];
  late final Realtime _rt = context.read<Realtime>();
  double? _riderLat, _riderLng;

  static const _steps = [
    'Placed',
    'Accepted',
    'Packing',
    'ReadyForPickup',
    'OutForDelivery',
    'Delivered'
  ];

  @override
  void initState() {
    super.initState();
    _load();
    _rt.joinOrder(widget.orderId);
    _subs.add(_rt.orders
        .where((e) => e.orderId == widget.orderId)
        .listen((_) => _load()));
    _subs.add(_rt.riderLocations
        .where((e) => e.orderId == widget.orderId)
        .listen((e) => setState(() {
              _riderLat = e.latitude;
              _riderLng = e.longitude;
            })));
  }

  @override
  void dispose() {
    for (final s in _subs) {
      s.cancel();
    }
    _rt.leaveOrder(widget.orderId);
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final o = await context.read<Api>().order(widget.orderId);
      if (mounted) {
        setState(() {
          _order = o;
          _riderLat ??= o.riderLatitude;
          _riderLng ??= o.riderLongitude;
        });
      }
    } catch (e) {
      if (mounted) showError(context, e);
    }
  }

  Future<void> _cancel() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Cancel this order?'),
        content: const Text('Any online payment is refunded.'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Keep it')),
          FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Cancel order')),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    try {
      final o = await context
          .read<Api>()
          .cancelOrder(widget.orderId, 'Changed my mind');
      setState(() => _order = o);
    } catch (e) {
      if (mounted) showError(context, e);
    }
  }

  @override
  Widget build(BuildContext context) {
    final o = _order;
    return Scaffold(
      appBar:
          AppBar(title: Text(o == null ? 'Order' : 'Order #${o.orderNumber}')),
      body: o == null
          ? const Center(child: CircularProgressIndicator())
          : RefreshIndicator(
              onRefresh: _load,
              child: ListView(padding: const EdgeInsets.all(16), children: [
                _Hero(order: o),
                const SizedBox(height: 12),
                if (o.status == 'OutForDelivery' ||
                    o.status == 'ReadyForPickup' ||
                    o.status == 'Packing')
                  Card(
                    child: SizedBox(
                      height: 160,
                      child: CustomPaint(
                        painter: _TrackPainter(
                          storeLat: o.storeLatitude,
                          storeLng: o.storeLongitude,
                          homeLat: o.deliveryLatitude,
                          homeLng: o.deliveryLongitude,
                          riderLat: _riderLat,
                          riderLng: _riderLng,
                        ),
                      ),
                    ),
                  ),
                if (o.deliveryCode != null && !o.isFinal)
                  Card(
                    color: Brand.accentLight,
                    child: ListTile(
                      leading: const Icon(Icons.pin_outlined),
                      title: const Text('Delivery code'),
                      subtitle:
                          const Text('Share this with the rider at your door'),
                      trailing: Text(o.deliveryCode!,
                          style: const TextStyle(
                              fontSize: 24,
                              fontWeight: FontWeight.w900,
                              letterSpacing: 4)),
                    ),
                  ),
                if (o.rider != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 10),
                    child: Card(
                      child: ListTile(
                        leading: const CircleAvatar(
                            backgroundColor: Brand.primaryLight,
                            child: Text('🛵')),
                        title: Text(o.rider!.display,
                            style:
                                const TextStyle(fontWeight: FontWeight.w700)),
                        subtitle:
                            Text('Your delivery partner · ${o.rider!.phone}'),
                      ),
                    ),
                  ),
                const SizedBox(height: 12),
                if (!['Cancelled', 'Rejected', 'PendingPayment']
                    .contains(o.status))
                  _Steps(current: o.status, steps: _steps, history: o.history),
                if (o.cancelReason != null)
                  Card(
                      child: ListTile(
                          leading: const Icon(Icons.info_outline),
                          title: Text(o.cancelReason!))),
                const SizedBox(height: 12),
                Card(
                  child: Column(children: [
                    for (final i in o.items)
                      ListTile(
                        dense: true,
                        leading: IconTile(icon: i.icon, size: 36),
                        title: Text(i.productName),
                        subtitle: Text(
                            '${i.quantity} × ${rupees(i.unitPrice)} · ${i.unit}'),
                        trailing: Text(rupees(i.lineTotal),
                            style:
                                const TextStyle(fontWeight: FontWeight.w700)),
                      ),
                    const Divider(height: 1),
                    ListTile(
                      title: const Text('Total paid',
                          style: TextStyle(fontWeight: FontWeight.w800)),
                      subtitle: Text(
                          '${o.paymentMethod == 'Online' ? 'Online' : 'Cash on delivery'} · ${o.paymentStatus}'),
                      trailing: Text(rupees(o.total),
                          style: const TextStyle(
                              fontWeight: FontWeight.w900, fontSize: 16)),
                    ),
                  ]),
                ),
                const SizedBox(height: 8),
                Text('Deliver to: ${o.addressText}',
                    style: const TextStyle(color: Brand.ink2)),
                const SizedBox(height: 16),
                if (o.status == 'PendingPayment')
                  FilledButton(
                    onPressed: () async {
                      try {
                        final paid = await showMockPayment(context, o);
                        if (paid != null) setState(() => _order = paid);
                      } catch (e) {
                        if (mounted) showError(context, e);
                      }
                    },
                    child: const Text('Complete payment'),
                  ),
                if (o.status == 'Placed' || o.status == 'PendingPayment')
                  TextButton(
                      onPressed: _cancel,
                      style: TextButton.styleFrom(foregroundColor: Brand.red),
                      child: const Text('Cancel order')),
              ]),
            ),
    );
  }
}

class _Hero extends StatelessWidget {
  final Order order;
  const _Hero({required this.order});
  @override
  Widget build(BuildContext context) {
    final (emoji, title) = switch (order.status) {
      'PendingPayment' => ('💳', 'Waiting for payment'),
      'Placed' => ('🧾', 'Order placed, waiting for the store'),
      'Accepted' => ('✅', 'Store has accepted your order'),
      'Packing' => ('🛍️', 'Packing your items'),
      'ReadyForPickup' => ('📦', 'Packed and ready for the rider'),
      'OutForDelivery' => ('🛵', 'On the way to you'),
      'Delivered' => ('🎉', 'Delivered. Enjoy!'),
      'Cancelled' => ('✖️', 'Order cancelled'),
      _ => ('⚠️', 'Store couldn\'t take this order'),
    };
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
          color: order.isFinal ? Colors.white : Brand.primary,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: Brand.line)),
      child: Row(children: [
        Text(emoji, style: const TextStyle(fontSize: 38)),
        const SizedBox(width: 14),
        Expanded(
          child:
              Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(title,
                style: TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w800,
                    color: order.isFinal ? Brand.ink : Colors.white)),
            const SizedBox(height: 2),
            Text(
              order.slotType == 'Scheduled' && order.scheduledFor != null
                  ? 'Scheduled for ${timeLabel(order.scheduledFor!)}'
                  : 'From ${order.storeName}',
              style:
                  TextStyle(color: order.isFinal ? Brand.ink3 : Colors.white70),
            ),
          ]),
        ),
      ]),
    );
  }
}

class _Steps extends StatelessWidget {
  final String current;
  final List<String> steps;
  final List<OrderEventItem> history;
  const _Steps(
      {required this.current, required this.steps, required this.history});
  @override
  Widget build(BuildContext context) {
    final idx = steps.indexOf(current);
    return Card(
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Column(children: [
          for (var i = 0; i < steps.length; i++)
            ListTile(
              dense: true,
              leading: Icon(
                  i <= idx ? Icons.check_circle : Icons.radio_button_unchecked,
                  color: i <= idx ? Brand.primary : Brand.line),
              title: Text(statusLabels[steps[i]] ?? steps[i],
                  style: TextStyle(
                      fontWeight: i == idx ? FontWeight.w800 : FontWeight.w500,
                      color: i <= idx ? Brand.ink : Brand.ink3)),
              trailing: Text(_timeOf(steps[i]),
                  style: const TextStyle(color: Brand.ink3, fontSize: 12)),
            ),
        ]),
      ),
    );
  }

  String _timeOf(String status) {
    for (final h in history) {
      if (h.status == status) return timeLabel(h.at).split(', ').last;
    }
    return '';
  }
}

/// A tiny map-less sketch of store → rider → home. Swap for google_maps_flutter / flutter_map in production.
class _TrackPainter extends CustomPainter {
  final double storeLat, storeLng, homeLat, homeLng;
  final double? riderLat, riderLng;
  _TrackPainter(
      {required this.storeLat,
      required this.storeLng,
      required this.homeLat,
      required this.homeLng,
      this.riderLat,
      this.riderLng});

  @override
  void paint(Canvas canvas, Size size) {
    const pad = 36.0;
    final minLat = [storeLat, homeLat, if (riderLat != null) riderLat!]
        .reduce((a, b) => a < b ? a : b);
    final maxLat = [storeLat, homeLat, if (riderLat != null) riderLat!]
        .reduce((a, b) => a > b ? a : b);
    final minLng = [storeLng, homeLng, if (riderLng != null) riderLng!]
        .reduce((a, b) => a < b ? a : b);
    final maxLng = [storeLng, homeLng, if (riderLng != null) riderLng!]
        .reduce((a, b) => a > b ? a : b);
    Offset at(double lat, double lng) {
      final x = maxLng == minLng ? .5 : (lng - minLng) / (maxLng - minLng);
      final y = maxLat == minLat ? .5 : 1 - (lat - minLat) / (maxLat - minLat);
      return Offset(pad + x * (size.width - pad * 2),
          pad / 1.5 + y * (size.height - pad * 1.4));
    }

    final s = at(storeLat, storeLng), h = at(homeLat, homeLng);
    canvas.drawLine(
        s,
        h,
        Paint()
          ..color = Brand.line
          ..strokeWidth = 4
          ..strokeCap = StrokeCap.round);
    void pin(Offset p, String emoji) {
      canvas.drawCircle(p, 17, Paint()..color = Colors.white);
      canvas.drawCircle(
          p,
          17,
          Paint()
            ..color = Brand.primary
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2);
      final tp = TextPainter(
          text: TextSpan(text: emoji, style: const TextStyle(fontSize: 18)),
          textDirection: TextDirection.ltr)
        ..layout();
      tp.paint(canvas, p - Offset(tp.width / 2, tp.height / 2));
    }

    pin(s, '🏬');
    pin(h, '🏠');
    if (riderLat != null && riderLng != null)
      pin(at(riderLat!, riderLng!), '🛵');
  }

  @override
  bool shouldRepaint(covariant _TrackPainter old) =>
      old.riderLat != riderLat || old.riderLng != riderLng;
}
