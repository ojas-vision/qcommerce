import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../core/models.dart';
import '../core/session.dart';
import 'theme.dart';

/// The Nimbu mark: a lime slice on a leaf-green tile (same artwork as branding/nimbu-logo.svg).
class NimbuLogo extends StatelessWidget {
  final double size;
  const NimbuLogo({super.key, this.size = 40});
  @override
  Widget build(BuildContext context) =>
      CustomPaint(size: Size.square(size), painter: _LogoPainter());
}

class _LogoPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final s = size.width / 64;
    canvas.scale(s);
    canvas.drawRRect(
        RRect.fromRectAndRadius(
            const Rect.fromLTWH(0, 0, 64, 64), const Radius.circular(16)),
        Paint()..color = Brand.green);
    const c = Offset(32, 33);
    canvas.drawCircle(c, 20, Paint()..color = Brand.lime);
    canvas.drawCircle(c, 16.5, Paint()..color = const Color(0xFFFFF3B0));
    final seg = Paint()
      ..color = Brand.lime
      ..strokeWidth = 2.4
      ..strokeCap = StrokeCap.round;
    for (var i = 0; i < 6; i++) {
      final a = -math.pi / 2 + i * math.pi / 3;
      canvas.drawLine(c, c + Offset(math.cos(a) * 15, math.sin(a) * 15), seg);
    }
    canvas.drawCircle(c, 2.6, Paint()..color = Brand.lime);
    final leaf = Path()
      ..moveTo(42, 9)
      ..cubicTo(48, 9, 52, 12, 53, 17)
      ..cubicTo(48, 18, 43, 16, 41, 12)
      ..close();
    canvas.drawPath(leaf, Paint()..color = const Color(0xFF7BD389));
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

/// Emoji tile used instead of product photos (keeps the demo free of copyrighted images).
class IconTile extends StatelessWidget {
  final String? icon;
  final double size;
  final Color color;
  const IconTile(
      {super.key, this.icon, this.size = 44, this.color = Brand.greenLight});
  @override
  Widget build(BuildContext context) => Container(
        width: size,
        height: size,
        alignment: Alignment.center,
        decoration: BoxDecoration(
            color: color, borderRadius: BorderRadius.circular(size * 0.24)),
        child: Text(icon ?? '🛒', style: TextStyle(fontSize: size * 0.55)),
      );
}

class StatusChip extends StatelessWidget {
  final String status;
  final String? label;
  const StatusChip(this.status, {super.key, this.label});
  @override
  Widget build(BuildContext context) {
    final c = statusColor(status);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
      decoration: BoxDecoration(
          color: c.withOpacity(.12), borderRadius: BorderRadius.circular(99)),
      child: Text(label ?? statusLabels[status] ?? status,
          style:
              TextStyle(color: c, fontWeight: FontWeight.w700, fontSize: 12)),
    );
  }
}

/// "ADD" button that turns into a − n + stepper once the item is in the cart.
class QtyStepper extends StatelessWidget {
  final int qty;
  final int max;
  final ValueChanged<int> onChanged;
  const QtyStepper(
      {super.key, required this.qty, required this.onChanged, this.max = 50});

  @override
  Widget build(BuildContext context) {
    if (max <= 0) {
      return const SizedBox(
          height: 34,
          child: Center(
              child: Text('Sold out',
                  style: TextStyle(
                      color: Brand.ink3, fontWeight: FontWeight.w600))));
    }
    if (qty == 0) {
      return SizedBox(
        height: 34,
        child: OutlinedButton(
          style: OutlinedButton.styleFrom(
              minimumSize: const Size(72, 34),
              padding: EdgeInsets.zero,
              backgroundColor: Colors.white),
          onPressed: () => onChanged(1),
          child:
              const Text('ADD', style: TextStyle(fontWeight: FontWeight.w800)),
        ),
      );
    }
    return Container(
      height: 34,
      decoration: BoxDecoration(
          color: Brand.green, borderRadius: BorderRadius.circular(10)),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        _btn(Icons.remove, () => onChanged(qty - 1)),
        Text('$qty',
            style: const TextStyle(
                color: Colors.white, fontWeight: FontWeight.w800)),
        _btn(Icons.add, qty < max ? () => onChanged(qty + 1) : null),
      ]),
    );
  }

  Widget _btn(IconData icon, VoidCallback? onTap) => InkWell(
        onTap: onTap,
        child: SizedBox(
            width: 30,
            height: 34,
            child: Icon(icon,
                size: 16,
                color: onTap == null ? Colors.white38 : Colors.white)),
      );
}

class ProductCard extends StatelessWidget {
  final Product product;
  final int qty;
  final ValueChanged<int> onQty;
  const ProductCard(
      {super.key,
      required this.product,
      required this.qty,
      required this.onQty});

  @override
  Widget build(BuildContext context) {
    final p = product;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(10),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Stack(children: [
            AspectRatio(
              aspectRatio: 1.25,
              child: Container(
                decoration: BoxDecoration(
                    color: Brand.bg, borderRadius: BorderRadius.circular(10)),
                alignment: Alignment.center,
                child:
                    Text(p.icon ?? '🛒', style: const TextStyle(fontSize: 46)),
              ),
            ),
            if (p.discountPercent > 0)
              Positioned(
                left: 0,
                top: 0,
                child: Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                  decoration: const BoxDecoration(
                      color: Brand.green,
                      borderRadius: BorderRadius.only(
                          topLeft: Radius.circular(10),
                          bottomRight: Radius.circular(8))),
                  child: Text('${p.discountPercent}% OFF',
                      style: const TextStyle(
                          color: Colors.white,
                          fontSize: 10,
                          fontWeight: FontWeight.w800)),
                ),
              ),
          ]),
          const SizedBox(height: 8),
          Text(p.name,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontWeight: FontWeight.w600, height: 1.2)),
          const SizedBox(height: 2),
          Text(p.unit, style: const TextStyle(color: Brand.ink3, fontSize: 12)),
          if (p.stock > 0 && p.stock <= 5)
            Text('Only ${p.stock} left',
                style: const TextStyle(
                    color: Color(0xFFB7791F),
                    fontSize: 11,
                    fontWeight: FontWeight.w600)),
          const Spacer(),
          Row(children: [
            Expanded(
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(rupees(p.price),
                        style: const TextStyle(fontWeight: FontWeight.w800)),
                    if (p.mrp > p.price)
                      Text(rupees(p.mrp),
                          style: const TextStyle(
                              color: Brand.ink3,
                              fontSize: 11,
                              decoration: TextDecoration.lineThrough)),
                  ]),
            ),
            QtyStepper(qty: qty, max: p.stock, onChanged: onQty),
          ]),
        ]),
      ),
    );
  }
}

/// Shows an API error as a snackbar.
void showError(BuildContext context, Object e) {
  final msg = e is ApiException ? e.message : e.toString();
  ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(msg),
      backgroundColor: Brand.red,
      behavior: SnackBarBehavior.floating));
}

void showInfo(BuildContext context, String msg) {
  ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(msg), behavior: SnackBarBehavior.floating));
}

/// Pull-to-refresh friendly empty / error state.
class EmptyState extends StatelessWidget {
  final String emoji, title;
  final String? subtitle;
  final Widget? action;
  const EmptyState(
      {super.key,
      required this.emoji,
      required this.title,
      this.subtitle,
      this.action});
  @override
  Widget build(BuildContext context) => ListView(
        padding: const EdgeInsets.all(32),
        children: [
          const SizedBox(height: 40),
          Text(emoji,
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 54)),
          const SizedBox(height: 12),
          Text(title,
              textAlign: TextAlign.center,
              style:
                  const TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
          if (subtitle != null) ...[
            const SizedBox(height: 6),
            Text(subtitle!,
                textAlign: TextAlign.center,
                style: const TextStyle(color: Brand.ink3)),
          ],
          if (action != null) ...[
            const SizedBox(height: 16),
            Center(child: action!)
          ],
        ],
      );
}

/// Chip row to switch between the roles a user holds (shown only when they have more than one).
class RoleSwitcher extends StatelessWidget {
  final Session session;
  const RoleSwitcher({super.key, required this.session});
  @override
  Widget build(BuildContext context) {
    final roles = session.user?.roles ?? const [];
    if (roles.length < 2) return const SizedBox.shrink();
    return PopupMenuButton<Role>(
      tooltip: 'Switch role',
      onSelected: session.switchRole,
      itemBuilder: (_) => [
        for (final r in roles)
          CheckedPopupMenuItem(
              value: r,
              checked: r == session.activeRole,
              child: Text('${roleLabel(r)} mode')),
      ],
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(
            color: Brand.limeLight, borderRadius: BorderRadius.circular(99)),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          const Icon(Icons.swap_horiz, size: 16),
          const SizedBox(width: 4),
          Text(roleLabel(session.activeRole ?? Role.customer),
              style: const TextStyle(fontWeight: FontWeight.w700)),
        ]),
      ),
    );
  }
}
