import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import 'core/api.dart';
import 'core/models.dart';
import 'core/notifications.dart';
import 'core/realtime.dart';
import 'core/session.dart';
import 'features/admin/admin_screens.dart';
import 'features/auth/login_screen.dart';
import 'features/customer/order_screens.dart';
import 'features/customer/shop_screens.dart';
import 'features/customer/shop_state.dart';
import 'features/rider/rider_screens.dart';
import 'features/shared/notifications_ui.dart';
import 'features/shared/profile_screen.dart';
import 'features/store/store_screens.dart';
import 'ui/theme.dart';
import 'ui/widgets.dart';

/// Lets notification taps open screens from outside the widget tree.
final navigatorKey = GlobalKey<NavigatorState>();

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  final session = Session()..restore();
  runApp(OjasApp(session: session));
}

class OjasApp extends StatelessWidget {
  final Session session;
  const OjasApp({super.key, required this.session});

  @override
  Widget build(BuildContext context) {
    return MultiProvider(
      providers: [
        ChangeNotifierProvider.value(value: session),
        Provider(create: (_) => Api(session)),
        ChangeNotifierProvider(create: (_) => Realtime(session)),
        ChangeNotifierProvider(
            create: (c) => Notifications(session, c.read<Realtime>())
              ..onOpen = (n) => openNotification(n, session)),
        // Above MaterialApp so pushed screens (cart, category, search) share the same cart.
        ChangeNotifierProvider(create: (c) => ShopState(c.read<Api>())),
      ],
      child: MaterialApp(
        title: 'Ojas',
        debugShowCheckedModeBanner: false,
        theme: buildTheme(),
        navigatorKey: navigatorKey,
        // The banner sits above every screen, so it shows wherever the user is.
        builder: (context, child) => NotificationBannerHost(child: child!),
        home: const RoleRouter(),
      ),
    );
  }
}

/// Opens what a tapped notification is about, switching to the right role first if needed.
Future<void> openNotification(AppNotification n, Session session) async {
  final nav = navigatorKey.currentState;
  final user = session.user;
  if (nav == null || user == null) return;
  nav.popUntil((r) => r.isFirst);
  final orderId = n.orderId;

  Future<void> asRole(Role r) async {
    if (session.activeRole != r && user.roles.contains(r)) {
      await session.switchRole(r);
      await Future.delayed(const Duration(milliseconds: 250));
    }
  }

  if (n.kind == 'order.new') return asRole(Role.storeStaff); // the queue is the store's home screen
  if (n.kind.startsWith('delivery.')) {
    await asRole(Role.rider);
    if (n.kind == 'delivery.ready' && orderId != null) {
      nav.push(MaterialPageRoute(builder: (_) => DeliveryScreen(orderId: orderId)));
    }
    return;
  }
  if (orderId == null) return;
  if (session.activeRole == Role.storeStaff || session.activeRole == Role.admin) return;
  await asRole(Role.customer);
  nav.push(MaterialPageRoute(builder: (_) => OrderTrackingScreen(orderId: orderId)));
}

/// One app, every role: after sign-in this shows the screens for the user's active role.
/// Users holding several roles switch with the role chip or from Account.
class RoleRouter extends StatelessWidget {
  const RoleRouter({super.key});

  @override
  Widget build(BuildContext context) {
    final session = context.watch<Session>();
    if (!session.ready) {
      return const Scaffold(body: Center(child: OjasLogo(size: 72)));
    }
    if (!session.isLoggedIn) return const LoginScreen();

    // Keyed so each role (and each user) gets fresh state.
    final key = ValueKey('${session.user!.id}:${session.activeRole}');
    return switch (session.activeRole ?? Role.customer) {
      Role.customer => CustomerShell(key: key),
      Role.rider => RiderHome(key: key),
      Role.storeStaff => StoreHome(key: key),
      Role.admin => AdminHome(key: key),
    };
  }
}

class CustomerShell extends StatefulWidget {
  const CustomerShell({super.key});
  @override
  State<CustomerShell> createState() => _CustomerShellState();
}

class _CustomerShellState extends State<CustomerShell> {
  int _tab = 0;

  @override
  void initState() {
    super.initState();
    // Fresh shopping context for whoever just signed in (the shell is keyed per user and role).
    final shop = context.read<ShopState>()..reset();
    shop.init();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: IndexedStack(index: _tab, children: [
        ShopHome(onSeeAllCategories: () => setState(() => _tab = 1)),
        const CategoriesTab(),
        const OrdersScreen(),
        const ProfileScreen(embedded: true)
      ]),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _tab,
        onDestinationSelected: (i) => setState(() => _tab = i),
        destinations: const [
          NavigationDestination(
              icon: Icon(Icons.home_outlined),
              selectedIcon: Icon(Icons.home_rounded),
              label: 'Home'),
          NavigationDestination(
              icon: Icon(Icons.grid_view_outlined),
              selectedIcon: Icon(Icons.grid_view_rounded),
              label: 'Categories'),
          NavigationDestination(
              icon: Icon(Icons.receipt_long_outlined),
              selectedIcon: Icon(Icons.receipt_long),
              label: 'Orders'),
          NavigationDestination(
              icon: Icon(Icons.person_outline),
              selectedIcon: Icon(Icons.person),
              label: 'Account'),
        ],
      ),
    );
  }
}
