import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/config.dart';
import '../../core/models.dart';
import '../../core/session.dart';
import '../../ui/theme.dart';
import '../../ui/widgets.dart';

class ProfileScreen extends StatelessWidget {
  final bool embedded;
  const ProfileScreen({super.key, this.embedded = false});

  @override
  Widget build(BuildContext context) {
    final session = context.watch<Session>();
    final u = session.user;
    if (u == null) return const SizedBox.shrink();
    return Scaffold(
      appBar: AppBar(
          title: const Text('Account'), automaticallyImplyLeading: !embedded),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        Card(
          child: ListTile(
            leading: const CircleAvatar(
                backgroundColor: Brand.accent,
                child: Icon(Icons.person, color: Brand.ink)),
            title: Text(u.displayName,
                style: const TextStyle(fontWeight: FontWeight.w800)),
            subtitle: Text(u.phone),
          ),
        ),
        const SizedBox(height: 16),
        const Text('Your roles', style: TextStyle(fontWeight: FontWeight.w800)),
        const SizedBox(height: 4),
        const Text('Each role unlocks its own screens. Tap one to switch.',
            style: TextStyle(color: Brand.ink3)),
        const SizedBox(height: 8),
        Card(
          child: Column(children: [
            for (final r in u.roles)
              ListTile(
                leading: Icon(switch (r) {
                  Role.customer => Icons.shopping_basket_outlined,
                  Role.rider => Icons.delivery_dining_outlined,
                  Role.storeStaff => Icons.storefront_outlined,
                  Role.admin => Icons.admin_panel_settings_outlined,
                }),
                title: Text('${roleLabel(r)} · ${roleToApi(r)}'),
                subtitle:
                    (r == Role.storeStaff || r == Role.rider) && u.store != null
                        ? Text(u.store!.name)
                        : null,
                trailing: r == session.activeRole
                    ? const Icon(Icons.check_circle, color: Brand.primary)
                    : null,
                onTap: () {
                  session.switchRole(r);
                  Navigator.of(context).popUntil((route) => route.isFirst);
                },
              ),
          ]),
        ),
        TextButton.icon(
          icon: const Icon(Icons.refresh),
          label: const Text('Check for new roles'),
          onPressed: () async {
            await session.reloadRoles();
            if (context.mounted)
              showInfo(context,
                  'Roles: ${session.user?.roles.map(roleToApi).join(', ')}');
          },
        ),
        const SizedBox(height: 24),
        OutlinedButton.icon(
          icon: const Icon(Icons.logout),
          label: const Text('Sign out'),
          onPressed: () {
            Navigator.of(context).popUntil((route) => route.isFirst);
            session.logout();
          },
        ),
        const SizedBox(height: 24),
        Text('API: ${AppConfig.apiBaseUrl}',
            textAlign: TextAlign.center,
            style: const TextStyle(color: Brand.ink3, fontSize: 12)),
      ]),
    );
  }
}
