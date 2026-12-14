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

/// Admin on the go: live numbers and role management. The full console is the Angular web app.
class AdminHome extends StatefulWidget {
  const AdminHome({super.key});
  @override
  State<AdminHome> createState() => _AdminHomeState();
}

class _AdminHomeState extends State<AdminHome> {
  int _tab = 0;
  @override
  Widget build(BuildContext context) {
    final session = context.watch<Session>();
    return Scaffold(
      appBar: AppBar(
        title: Text(_tab == 0 ? 'Today' : 'Users & roles',
            style: const TextStyle(fontWeight: FontWeight.w800)),
        actions: [
          RoleSwitcher(session: session),
          const NotificationBell(),
          IconButton(
              icon: const Icon(Icons.person_outline),
              onPressed: () => Navigator.push(context,
                  MaterialPageRoute(builder: (_) => const ProfileScreen()))),
        ],
      ),
      body: IndexedStack(index: _tab, children: const [_Dashboard(), _Users()]),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _tab,
        onDestinationSelected: (i) => setState(() => _tab = i),
        destinations: const [
          NavigationDestination(
              icon: Icon(Icons.insights_outlined), label: 'Dashboard'),
          NavigationDestination(
              icon: Icon(Icons.group_outlined), label: 'Users'),
        ],
      ),
    );
  }
}

class _Dashboard extends StatefulWidget {
  const _Dashboard();
  @override
  State<_Dashboard> createState() => _DashboardState();
}

class _DashboardState extends State<_Dashboard> {
  Map<String, dynamic>? _d;
  StreamSubscription? _sub;
  Timer? _debounce;

  @override
  void initState() {
    super.initState();
    _load();
    _sub = context.read<Realtime>().orders.listen((_) {
      _debounce?.cancel();
      _debounce = Timer(const Duration(milliseconds: 500), _load);
    });
  }

  @override
  void dispose() {
    _sub?.cancel();
    _debounce?.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final d = await context.read<Api>().dashboard();
      if (mounted) setState(() => _d = d);
    } catch (e) {
      if (mounted) showError(context, e);
    }
  }

  @override
  Widget build(BuildContext context) {
    final d = _d;
    if (d == null) return const Center(child: CircularProgressIndicator());
    final active = Map<String, dynamic>.from(d['activeByStatus'] as Map);
    final recent = (d['recentOrders'] as List)
        .map((e) => OrderSummary.fromJson(e))
        .toList();
    Widget kpi(String label, String value) => Card(
          child: Padding(
            padding: const EdgeInsets.all(14),
            child:
                Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(label,
                  style: const TextStyle(color: Brand.ink3, fontSize: 12)),
              const SizedBox(height: 4),
              Text(value,
                  style: const TextStyle(
                      fontSize: 22, fontWeight: FontWeight.w900)),
            ]),
          ),
        );
    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(padding: const EdgeInsets.all(16), children: [
        GridView.count(
          crossAxisCount: 2,
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          mainAxisSpacing: 10,
          crossAxisSpacing: 10,
          childAspectRatio: 1.9,
          children: [
            kpi('Orders today', '${d['ordersToday']}'),
            kpi('Delivered revenue',
                rupees((d['revenueToday'] as num).toDouble())),
            kpi('Active orders', '${d['activeOrders']}'),
            kpi('Riders online', '${d['ridersOnline']} / ${d['riders']}'),
            kpi(
                'Avg. to door',
                d['avgDeliveryMinutesToday'] == null
                    ? '—'
                    : '${d['avgDeliveryMinutesToday']} min'),
            kpi('Low-stock items', '${d['lowStockItems']}'),
          ],
        ),
        const SizedBox(height: 16),
        const Text('Active pipeline',
            style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
        const SizedBox(height: 8),
        Wrap(spacing: 8, runSpacing: 8, children: [
          for (final s in [
            'Placed',
            'Accepted',
            'Packing',
            'ReadyForPickup',
            'OutForDelivery'
          ])
            StatusChip(s, label: '${statusLabels[s]}: ${active[s] ?? 0}'),
        ]),
        const SizedBox(height: 16),
        const Text('Latest orders',
            style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
        const SizedBox(height: 8),
        for (final o in recent)
          ListTile(
            contentPadding: EdgeInsets.zero,
            title: Text('#${o.orderNumber} · ${o.customerName ?? ''}'),
            subtitle: Text(
                '${o.storeName} · ${rupees(o.total)}${o.riderName != null ? ' · 🛵 ${o.riderName}' : ''}'),
            trailing: StatusChip(o.status),
          ),
      ]),
    );
  }
}

class _Users extends StatefulWidget {
  const _Users();
  @override
  State<_Users> createState() => _UsersState();
}

class _UsersState extends State<_Users> {
  List<AppUser>? _users;
  List<StoreRef> _stores = [];
  String _search = '';
  Timer? _debounce;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final api = context.read<Api>();
    try {
      final results =
          await Future.wait([api.users(search: _search), api.stores()]);
      if (mounted) {
        setState(() {
          _users = (results[0] as Paged<AppUser>).items;
          _stores = results[1] as List<StoreRef>;
        });
      }
    } catch (e) {
      if (mounted) showError(context, e);
    }
  }

  Future<void> _edit(AppUser u) async {
    final roles = {...u.roles};
    String? storeId = u.store?.id;
    final saved = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheet) => SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
            child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(u.displayName,
                      style: const TextStyle(
                          fontSize: 18, fontWeight: FontWeight.w800)),
                  Text(u.phone, style: const TextStyle(color: Brand.ink3)),
                  const SizedBox(height: 8),
                  for (final r in Role.values)
                    CheckboxListTile(
                      contentPadding: EdgeInsets.zero,
                      value: roles.contains(r),
                      title: Text(roleToApi(r)),
                      onChanged: (v) =>
                          setSheet(() => v! ? roles.add(r) : roles.remove(r)),
                    ),
                  if (roles.contains(Role.storeStaff) ||
                      roles.contains(Role.rider))
                    DropdownButtonFormField<String?>(
                      value: storeId,
                      decoration: const InputDecoration(labelText: 'Store'),
                      items: [
                        const DropdownMenuItem(
                            value: null, child: Text('— none —')),
                        for (final s in _stores)
                          DropdownMenuItem(value: s.id, child: Text(s.name)),
                      ],
                      onChanged: (v) => setSheet(() => storeId = v),
                    ),
                  const SizedBox(height: 12),
                  FilledButton(
                      onPressed:
                          roles.isEmpty ? null : () => Navigator.pop(ctx, true),
                      child: const Text('Save roles')),
                ]),
          ),
        ),
      ),
    );
    if (saved != true || !mounted) return;
    try {
      await context.read<Api>().setRoles(u.id, roles.toList(), storeId);
      await _load();
      if (mounted)
        showInfo(context,
            'Roles updated. They apply at the user\'s next sign-in or token refresh.');
    } catch (e) {
      if (mounted) showError(context, e);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Column(children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
        child: TextField(
          decoration: const InputDecoration(
              prefixIcon: Icon(Icons.search),
              hintText: 'Search name or phone',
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
      Expanded(
        child: _users == null
            ? const Center(child: CircularProgressIndicator())
            : RefreshIndicator(
                onRefresh: _load,
                child: ListView.builder(
                  padding: const EdgeInsets.all(8),
                  itemCount: _users!.length,
                  itemBuilder: (_, i) {
                    final u = _users![i];
                    return ListTile(
                      title: Text(u.displayName,
                          style: const TextStyle(fontWeight: FontWeight.w700)),
                      subtitle: Text(
                          '${u.phone}${u.store != null ? ' · ${u.store!.name}' : ''}\n${u.roles.map(roleToApi).join(' + ')}'),
                      isThreeLine: true,
                      trailing: const Icon(Icons.edit_outlined),
                      onTap: () => _edit(u),
                    );
                  },
                ),
              ),
      ),
    ]);
  }
}
