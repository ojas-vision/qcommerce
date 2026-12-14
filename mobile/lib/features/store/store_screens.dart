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

/// Store staff: live order queue and stock, for the store the admin assigned them to.
class StoreHome extends StatefulWidget {
  const StoreHome({super.key});
  @override
  State<StoreHome> createState() => _StoreHomeState();
}

class _StoreHomeState extends State<StoreHome> {
  int _tab = 0;
  @override
  Widget build(BuildContext context) {
    final session = context.watch<Session>();
    return Scaffold(
      appBar: AppBar(
        title: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(_tab == 0 ? 'Order queue' : 'Inventory',
              style: const TextStyle(fontWeight: FontWeight.w800)),
          Text(session.user?.store?.name ?? 'No store assigned',
              style: const TextStyle(fontSize: 12, color: Brand.ink3)),
        ]),
        actions: [
          RoleSwitcher(session: session),
          const NotificationBell(),
          IconButton(
              icon: const Icon(Icons.person_outline),
              onPressed: () => Navigator.push(context,
                  MaterialPageRoute(builder: (_) => const ProfileScreen()))),
        ],
      ),
      body: IndexedStack(index: _tab, children: const [_Queue(), _Inventory()]),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _tab,
        onDestinationSelected: (i) => setState(() => _tab = i),
        destinations: const [
          NavigationDestination(
              icon: Icon(Icons.receipt_long_outlined), label: 'Orders'),
          NavigationDestination(
              icon: Icon(Icons.inventory_2_outlined), label: 'Stock'),
        ],
      ),
    );
  }
}

class _Queue extends StatefulWidget {
  const _Queue();
  @override
  State<_Queue> createState() => _QueueState();
}

class _QueueState extends State<_Queue> {
  List<OrderSummary>? _orders;
  StreamSubscription? _sub;
  String? _busy;

  @override
  void initState() {
    super.initState();
    _load();
    _sub = context.read<Realtime>().orders.listen((e) {
      if (e.status == 'Placed' && mounted)
        showInfo(context, '🔔 New order #${e.orderNumber}');
      _load();
    });
  }

  @override
  void dispose() {
    _sub?.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final list = await context.read<Api>().storeQueue();
      if (mounted) setState(() => _orders = list);
    } catch (e) {
      if (mounted) showError(context, e);
    }
  }

  Future<void> _act(OrderSummary o, String action) async {
    String? reason;
    if (action == 'reject') {
      reason = await _askReason();
      if (reason == null) return;
    }
    setState(() => _busy = o.id);
    try {
      if (!mounted) return;
      await context.read<Api>().storeAction(o.id, action, reason: reason);
      await _load();
    } catch (e) {
      if (mounted) showError(context, e);
    } finally {
      if (mounted) setState(() => _busy = null);
    }
  }

  Future<String?> _askReason() {
    final c = TextEditingController(text: 'Items out of stock');
    return showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Reject order'),
        content: TextField(
            controller: c,
            decoration:
                const InputDecoration(labelText: 'Reason for the customer')),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx), child: const Text('Back')),
          FilledButton(
              onPressed: () => Navigator.pop(ctx, c.text.trim()),
              child: const Text('Reject')),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_orders == null)
      return const Center(child: CircularProgressIndicator());
    return RefreshIndicator(
      onRefresh: _load,
      child: _orders!.isEmpty
          ? const EmptyState(
              emoji: '☕',
              title: 'All caught up',
              subtitle: 'New orders appear here instantly.')
          : ListView.separated(
              padding: const EdgeInsets.all(16),
              itemCount: _orders!.length,
              separatorBuilder: (_, __) => const SizedBox(height: 10),
              itemBuilder: (_, i) {
                final o = _orders![i];
                final mins = DateTime.now().difference(o.createdAt).inMinutes;
                return Card(
                  child: Padding(
                    padding: const EdgeInsets.all(14),
                    child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(children: [
                            Text('#${o.orderNumber}',
                                style: const TextStyle(
                                    fontWeight: FontWeight.w800)),
                            const SizedBox(width: 8),
                            Text(mins < 1 ? 'just now' : '$mins min ago',
                                style: TextStyle(
                                    color: mins >= 5 ? Brand.red : Brand.ink3,
                                    fontSize: 12)),
                            const Spacer(),
                            StatusChip(o.status),
                          ]),
                          const SizedBox(height: 4),
                          Text(
                              '${o.itemCount} items · ${rupees(o.total)} · ${o.customerName ?? 'Customer'}'),
                          if (o.slotType == 'Scheduled' &&
                              o.scheduledFor != null)
                            Text('⏰ Deliver at ${timeLabel(o.scheduledFor!)}',
                                style: const TextStyle(
                                    color: Color(0xFF6B46C1),
                                    fontWeight: FontWeight.w600)),
                          if (o.riderName != null)
                            Text('🛵 ${o.riderName}',
                                style: const TextStyle(
                                    color: Brand.primary,
                                    fontWeight: FontWeight.w600)),
                          const SizedBox(height: 10),
                          Row(children: [
                            if (o.status == 'Placed') ...[
                              Expanded(
                                  child: FilledButton(
                                      onPressed: _busy == o.id
                                          ? null
                                          : () => _act(o, 'accept'),
                                      child: const Text('Accept'))),
                              const SizedBox(width: 8),
                              OutlinedButton(
                                onPressed: _busy == o.id
                                    ? null
                                    : () => _act(o, 'reject'),
                                style: OutlinedButton.styleFrom(
                                    foregroundColor: Brand.red,
                                    side: const BorderSide(color: Brand.red)),
                                child: const Text('Reject'),
                              ),
                            ],
                            if (o.status == 'Accepted')
                              Expanded(
                                  child: FilledButton(
                                      onPressed: _busy == o.id
                                          ? null
                                          : () => _act(o, 'start-packing'),
                                      child: const Text('Start packing'))),
                            if (o.status == 'Packing')
                              Expanded(
                                child: FilledButton(
                                  style: FilledButton.styleFrom(
                                      backgroundColor: Brand.accent,
                                      foregroundColor: Brand.ink),
                                  onPressed: _busy == o.id
                                      ? null
                                      : () => _act(o, 'ready'),
                                  child: const Text('Packed, ready for pickup'),
                                ),
                              ),
                            if (o.status == 'ReadyForPickup')
                              Text(
                                  o.riderName == null
                                      ? 'Waiting for a rider…'
                                      : 'Rider is on the way',
                                  style: const TextStyle(color: Brand.ink3)),
                            if (o.status == 'OutForDelivery')
                              const Text('With the rider',
                                  style: TextStyle(color: Brand.ink3)),
                          ]),
                        ]),
                  ),
                );
              },
            ),
    );
  }
}

class _Inventory extends StatefulWidget {
  const _Inventory();
  @override
  State<_Inventory> createState() => _InventoryState();
}

class _InventoryState extends State<_Inventory> {
  List<InventoryRow>? _rows;
  bool _lowOnly = false;
  String _search = '';
  Timer? _debounce;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final page = await context
          .read<Api>()
          .inventory(search: _search, lowOnly: _lowOnly);
      if (mounted) setState(() => _rows = page.items);
    } catch (e) {
      if (mounted) showError(context, e);
    }
  }

  Future<void> _adjust(InventoryRow r, int delta) async {
    try {
      final updated = await context.read<Api>().adjustStock(r.productId, delta);
      setState(() => _rows = [
            for (final x in _rows!) x.productId == r.productId ? updated : x
          ]);
    } catch (e) {
      if (mounted) showError(context, e);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Column(children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
        child: Row(children: [
          Expanded(
            child: TextField(
              decoration: const InputDecoration(
                  prefixIcon: Icon(Icons.search),
                  hintText: 'Search stock',
                  isDense: true),
              onChanged: (v) {
                _debounce?.cancel();
                _debounce = Timer(const Duration(milliseconds: 300), () {
                  _search = v.trim();
                  _load();
                });
              },
            ),
          ),
          const SizedBox(width: 8),
          FilterChip(
            label: const Text('Low'),
            selected: _lowOnly,
            onSelected: (v) {
              setState(() => _lowOnly = v);
              _load();
            },
          ),
        ]),
      ),
      Expanded(
        child: _rows == null
            ? const Center(child: CircularProgressIndicator())
            : RefreshIndicator(
                onRefresh: _load,
                child: ListView.builder(
                  padding: const EdgeInsets.all(16),
                  itemCount: _rows!.length,
                  itemBuilder: (_, i) {
                    final r = _rows![i];
                    final color = r.quantity == 0
                        ? Brand.red
                        : (r.quantity <= 5
                            ? const Color(0xFFB7791F)
                            : Brand.ink);
                    return ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: IconTile(icon: r.icon, size: 40),
                      title: Text(r.productName,
                          style: const TextStyle(fontWeight: FontWeight.w600)),
                      subtitle: Text('${r.unit} · ${r.categoryName}'),
                      trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                        IconButton(
                            icon: const Icon(Icons.remove_circle_outline),
                            onPressed:
                                r.quantity == 0 ? null : () => _adjust(r, -1)),
                        SizedBox(
                            width: 30,
                            child: Text('${r.quantity}',
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                    fontSize: 16,
                                    fontWeight: FontWeight.w800,
                                    color: color))),
                        IconButton(
                            icon: const Icon(Icons.add_circle_outline),
                            onPressed: () => _adjust(r, 1)),
                        TextButton(
                            onPressed: () => _adjust(r, 12),
                            child: const Text('+12')),
                      ]),
                    );
                  },
                ),
              ),
      ),
    ]);
  }
}
