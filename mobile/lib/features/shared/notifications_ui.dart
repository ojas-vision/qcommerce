import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/notifications.dart';
import '../../ui/theme.dart';

/// Bell icon with an unread badge. Opens the inbox.
class NotificationBell extends StatelessWidget {
  /// White icon for the gradient header on the customer home.
  final bool onDark;
  const NotificationBell({super.key, this.onDark = false});

  @override
  Widget build(BuildContext context) {
    final count = context.watch<Notifications>().unread;
    final icon = Icon(
        count > 0 ? Icons.notifications_rounded : Icons.notifications_none_rounded,
        color: onDark ? Colors.white : Brand.ink);
    return IconButton(
      tooltip: 'Notifications',
      onPressed: () => Navigator.push(
          context, MaterialPageRoute(builder: (_) => const NotificationsScreen())),
      icon: count == 0
          ? icon
          : Badge(
              label: Text(count > 9 ? '9+' : '$count'),
              backgroundColor: onDark ? Brand.accent : Brand.primary,
              textColor: onDark ? Brand.ink : Colors.white,
              child: icon,
            ),
    );
  }
}

/// The inbox: every notification this user got, newest first.
class NotificationsScreen extends StatefulWidget {
  const NotificationsScreen({super.key});
  @override
  State<NotificationsScreen> createState() => _NotificationsScreenState();
}

class _NotificationsScreenState extends State<NotificationsScreen> {
  @override
  void initState() {
    super.initState();
    context.read<Notifications>().load().catchError((_) {});
  }

  @override
  Widget build(BuildContext context) {
    final n = context.watch<Notifications>();
    return Scaffold(
      appBar: AppBar(
        title: const Text('Notifications', style: TextStyle(fontWeight: FontWeight.w800)),
        actions: [
          if (n.unread > 0)
            TextButton(onPressed: n.markAllRead, child: const Text('Mark all read')),
          PopupMenuButton<String>(
            onSelected: (_) async {
              final messenger = ScaffoldMessenger.of(context);
              try {
                final msg = await n.sendTest();
                messenger.showSnackBar(SnackBar(content: Text(msg)));
              } catch (e) {
                messenger.showSnackBar(SnackBar(content: Text('$e')));
              }
            },
            itemBuilder: (_) => const [
              PopupMenuItem(value: 'test', child: Text('Send me a test notification')),
            ],
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: n.load,
        child: n.loading && n.items.isEmpty
            ? const Center(child: CircularProgressIndicator())
            : n.items.isEmpty
                ? ListView(children: const [
                    SizedBox(height: 140),
                    Icon(Icons.notifications_none_rounded, size: 64, color: Brand.ink3),
                    SizedBox(height: 12),
                    Center(
                        child: Text('No notifications yet',
                            style: TextStyle(fontWeight: FontWeight.w700, fontSize: 16))),
                    SizedBox(height: 4),
                    Center(
                        child: Text('Order updates will show up here.',
                            style: TextStyle(color: Brand.ink3))),
                  ])
                : ListView.separated(
                    itemCount: n.items.length,
                    separatorBuilder: (_, __) => const Divider(height: 1, indent: 72),
                    itemBuilder: (_, i) => _Tile(n.items[i]),
                  ),
      ),
    );
  }
}

class _Tile extends StatelessWidget {
  final AppNotification item;
  const _Tile(this.item);

  @override
  Widget build(BuildContext context) {
    return Material(
      color: item.read ? Colors.transparent : Brand.primaryLight.withOpacity(0.55),
      child: ListTile(
        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
        leading: _KindIcon(item.kind),
        title: Text(item.title,
            style: TextStyle(fontWeight: item.read ? FontWeight.w600 : FontWeight.w800)),
        subtitle: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const SizedBox(height: 2),
          Text(item.body, style: const TextStyle(color: Brand.ink2)),
          const SizedBox(height: 4),
          Text(_ago(item.createdAt), style: const TextStyle(color: Brand.ink3, fontSize: 12)),
        ]),
        trailing: item.read
            ? null
            : Container(
                width: 9,
                height: 9,
                decoration: const BoxDecoration(color: Brand.primary, shape: BoxShape.circle)),
        onTap: () => context.read<Notifications>().open(item),
      ),
    );
  }
}

class _KindIcon extends StatelessWidget {
  final String kind;
  const _KindIcon(this.kind);
  @override
  Widget build(BuildContext context) {
    final good = kind == 'order.delivered' || kind == 'order.accepted';
    final bad = kind.endsWith('cancelled');
    return Container(
      width: 44,
      height: 44,
      decoration: BoxDecoration(
        gradient: good || bad ? null : Brand.gradient,
        color: good ? Brand.success : (bad ? Brand.red : null),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Icon(notificationIcon(kind), color: Colors.white, size: 22),
    );
  }
}

String _ago(DateTime t) {
  final d = DateTime.now().difference(t);
  if (d.inSeconds < 60) return 'Just now';
  if (d.inMinutes < 60) return '${d.inMinutes} min ago';
  if (d.inHours < 24) return '${d.inHours} h ago';
  return timeLabel(t);
}

/// Wraps the whole app: slides a banner in from the top when a notification arrives while the app is open.
class NotificationBannerHost extends StatefulWidget {
  final Widget child;
  const NotificationBannerHost({super.key, required this.child});
  @override
  State<NotificationBannerHost> createState() => _NotificationBannerHostState();
}

class _NotificationBannerHostState extends State<NotificationBannerHost> {
  StreamSubscription? _sub;
  AppNotification? _current;
  Timer? _hide;

  @override
  void initState() {
    super.initState();
    _sub = context.read<Notifications>().incoming.listen((n) {
      _hide?.cancel();
      setState(() => _current = n);
      _hide = Timer(const Duration(seconds: 5), () {
        if (mounted) setState(() => _current = null);
      });
    });
  }

  @override
  void dispose() {
    _sub?.cancel();
    _hide?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final n = _current;
    return Stack(children: [
      widget.child,
      AnimatedPositioned(
        duration: const Duration(milliseconds: 320),
        curve: Curves.easeOutBack,
        left: 12,
        right: 12,
        top: n == null ? -160 : MediaQuery.paddingOf(context).top + 8,
        child: n == null
            ? const SizedBox.shrink()
            : Dismissible(
                key: ValueKey(n.id),
                direction: DismissDirection.up,
                onDismissed: (_) => setState(() => _current = null),
                child: Material(
                  elevation: 10,
                  shadowColor: Colors.black38,
                  borderRadius: BorderRadius.circular(18),
                  color: Colors.white,
                  child: InkWell(
                    borderRadius: BorderRadius.circular(18),
                    onTap: () {
                      setState(() => _current = null);
                      context.read<Notifications>().open(n);
                    },
                    child: Padding(
                      padding: const EdgeInsets.all(12),
                      child: Row(children: [
                        _KindIcon(n.kind),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(n.title,
                                    style: const TextStyle(
                                        fontWeight: FontWeight.w800, fontSize: 15, color: Brand.ink)),
                                const SizedBox(height: 2),
                                Text(n.body,
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(color: Brand.ink2, fontSize: 13)),
                              ]),
                        ),
                      ]),
                    ),
                  ),
                ),
              ),
      ),
    ]);
  }
}
