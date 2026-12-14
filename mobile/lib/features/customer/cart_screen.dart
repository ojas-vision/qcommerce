import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../../core/api.dart';
import '../../core/models.dart';
import '../../ui/theme.dart';
import '../../ui/widgets.dart';
import 'address_screen.dart';
import 'order_screens.dart';
import 'shop_state.dart';

/// Cart and checkout: items, bill, address, delivery slot and payment.
class CartScreen extends StatefulWidget {
  const CartScreen({super.key});
  @override
  State<CartScreen> createState() => _CartScreenState();
}

class _CartScreenState extends State<CartScreen> {
  String _payment = 'CashOnDelivery';
  DateTime? _slot; // null = express
  bool _placing = false;

  /// Hourly slots from the next full hour + 1, for the next 10 hours, between 7 am and 11 pm.
  List<DateTime> get _slots {
    final now = DateTime.now();
    final start = DateTime(now.year, now.month, now.day, now.hour + 2);
    return [for (var i = 0; i < 10; i++) start.add(Duration(hours: i))]
        .where((d) => d.hour >= 7 && d.hour <= 22)
        .take(6)
        .toList();
  }

  String _slotLabel(DateTime s) {
    final now = DateTime.now();
    final sameDay =
        s.year == now.year && s.month == now.month && s.day == now.day;
    return '${sameDay ? '' : 'Tomorrow '}${DateFormat('h a').format(s)}';
  }

  Future<void> _place(ShopState shop) async {
    if (shop.address == null) return showAddressPicker(context);
    setState(() => _placing = true);
    final api = context.read<Api>();
    try {
      var order = await api.placeOrder(
        addressId: shop.address!.id,
        slotType: _slot == null ? 'Express' : 'Scheduled',
        scheduledFor: _slot,
        paymentMethod: _payment,
      );
      if (_payment == 'Online' && mounted) {
        final paid = await showMockPayment(context, order);
        if (paid != null) order = paid;
      }
      await shop.refreshCart();
      if (!mounted) return;
      Navigator.of(context)
        ..pop()
        ..push(MaterialPageRoute(
            builder: (_) => OrderTrackingScreen(orderId: order.id)));
    } catch (e) {
      if (mounted) showError(context, e);
      await shop.refreshCart();
    } finally {
      if (mounted) setState(() => _placing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final shop = context.watch<ShopState>();
    final cart = shop.cart;
    return Scaffold(
      appBar: AppBar(title: const Text('Checkout')),
      body: cart.items.isEmpty
          ? const EmptyState(
              emoji: '🛍️',
              title: 'Your cart is empty',
              subtitle: 'Add a few things and they\'ll be here in minutes.')
          : ListView(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 120),
              children: [
                  if (shop.store != null)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: Row(children: [
                        const Icon(Icons.bolt, color: Brand.primary),
                        const SizedBox(width: 6),
                        Text(
                            _slot == null
                                ? 'Arriving in ${shop.store!.etaMinutes} minutes'
                                : 'Scheduled for ${DateFormat('h:mm a').format(_slot!)}',
                            style: const TextStyle(
                                fontWeight: FontWeight.w800, fontSize: 16)),
                      ]),
                    ),
                  Card(
                    child: Column(children: [
                      for (final l in cart.items)
                        ListTile(
                          leading: IconTile(icon: l.icon),
                          title: Text(l.name,
                              style:
                                  const TextStyle(fontWeight: FontWeight.w600)),
                          subtitle: Text(
                            l.quantity > l.stock
                                ? '${l.unit} · only ${l.stock} in stock'
                                : l.unit,
                            style: TextStyle(
                                color: l.quantity > l.stock
                                    ? Brand.red
                                    : Brand.ink3),
                          ),
                          trailing:
                              Row(mainAxisSize: MainAxisSize.min, children: [
                            QtyStepper(
                                qty: l.quantity,
                                max: l.stock,
                                onChanged: (q) => shop
                                    .setQtyById(l.productId, q)
                                    .catchError((e) => showError(context, e))),
                            const SizedBox(width: 8),
                            SizedBox(
                                width: 56,
                                child: Text(rupees(l.lineTotal),
                                    textAlign: TextAlign.right,
                                    style: const TextStyle(
                                        fontWeight: FontWeight.w700))),
                          ]),
                        ),
                    ]),
                  ),
                  if (cart.deliveryFee > 0)
                    Padding(
                      padding: const EdgeInsets.only(top: 10),
                      child: Text(
                          'Add ${rupees(cart.freeDeliveryAbove - cart.subtotal)} more for free delivery',
                          style: const TextStyle(
                              color: Brand.primary,
                              fontWeight: FontWeight.w600)),
                    ),
                  const _H('Delivery slot'),
                  Wrap(spacing: 8, runSpacing: 4, children: [
                    ChoiceChip(
                        label: const Text('⚡ Express'),
                        selected: _slot == null,
                        onSelected: (_) => setState(() => _slot = null)),
                    for (final s in _slots)
                      ChoiceChip(
                          label: Text(_slotLabel(s)),
                          selected: _slot == s,
                          onSelected: (_) => setState(() => _slot = s)),
                  ]),
                  const _H('Deliver to'),
                  Card(
                    child: ListTile(
                      leading: const Icon(Icons.location_on_outlined),
                      title: Text(shop.address?.label ?? 'Add an address',
                          style: const TextStyle(fontWeight: FontWeight.w700)),
                      subtitle: shop.address == null
                          ? null
                          : Text(
                              '${shop.address!.short}, ${shop.address!.city}'),
                      trailing: const Text('Change',
                          style: TextStyle(
                              color: Brand.primary,
                              fontWeight: FontWeight.w700)),
                      onTap: () => showAddressPicker(context),
                    ),
                  ),
                  const _H('Payment'),
                  Card(
                    child: Column(children: [
                      RadioListTile(
                        value: 'CashOnDelivery',
                        groupValue: _payment,
                        onChanged: (v) => setState(() => _payment = v!),
                        title: const Text('Cash / UPI on delivery'),
                      ),
                      RadioListTile(
                        value: 'Online',
                        groupValue: _payment,
                        onChanged: (v) => setState(() => _payment = v!),
                        title: const Text('Pay online'),
                        subtitle: const Text('Test mode: no real money moves'),
                      ),
                    ]),
                  ),
                  const _H('Bill details'),
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(14),
                      child: Column(children: [
                        _BillRow('Item total', rupees(cart.subtotal)),
                        _BillRow(
                            'Delivery fee',
                            cart.deliveryFee == 0
                                ? 'FREE'
                                : rupees(cart.deliveryFee)),
                        _BillRow('Handling fee', rupees(cart.handlingFee)),
                        const Divider(),
                        _BillRow('To pay', rupees(cart.total), bold: true),
                      ]),
                    ),
                  ),
                ]),
      bottomNavigationBar: cart.items.isEmpty
          ? null
          : SafeArea(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: FilledButton(
                  onPressed:
                      _placing || shop.store == null || cart.hasStockIssues
                          ? null
                          : () => _place(shop),
                  child: Text(_placing
                      ? 'Placing order…'
                      : shop.store == null
                          ? 'We don\'t deliver to this address'
                          : cart.hasStockIssues
                              ? 'Some items are out of stock'
                              : '${_payment == 'Online' ? 'Pay' : 'Place order'} · ${rupees(cart.total)}'),
                ),
              ),
            ),
    );
  }
}

class _H extends StatelessWidget {
  final String text;
  const _H(this.text);
  @override
  Widget build(BuildContext context) => Padding(
      padding: const EdgeInsets.fromLTRB(2, 20, 0, 8),
      child: Text(text,
          style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15)));
}

class _BillRow extends StatelessWidget {
  final String label, value;
  final bool bold;
  const _BillRow(this.label, this.value, {this.bold = false});
  @override
  Widget build(BuildContext context) {
    final style = TextStyle(
        fontWeight: bold ? FontWeight.w800 : FontWeight.w500,
        fontSize: bold ? 16 : 14);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(children: [
        Expanded(child: Text(label, style: style)),
        Text(value, style: style)
      ]),
    );
  }
}

/// Stand-in for Razorpay's checkout sheet (test mode). Real integration: razorpay_flutter opens the gateway UI
/// with the same key id + gateway order id, then we verify the returned signature on the server exactly like here.
Future<Order?> showMockPayment(BuildContext context, Order order) async {
  final api = context.read<Api>();
  final payment = await api.createPayment(order.id);
  if (!context.mounted) return null;
  final success = await showModalBottomSheet<bool>(
    context: context,
    isDismissible: false,
    builder: (ctx) => SafeArea(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Row(children: [
                Icon(Icons.lock_outline, size: 18),
                SizedBox(width: 6),
                Text('Test payment gateway',
                    style:
                        TextStyle(fontWeight: FontWeight.w800, fontSize: 17)),
              ]),
              const SizedBox(height: 6),
              Text(
                  'Order #${order.orderNumber} · ${rupees(order.total)}\nGateway order: ${payment['providerOrderId']}',
                  style: const TextStyle(color: Brand.ink2)),
              const SizedBox(height: 16),
              FilledButton(
                  onPressed: () => Navigator.pop(ctx, true),
                  child: const Text('Simulate successful payment')),
              const SizedBox(height: 8),
              OutlinedButton(
                  onPressed: () => Navigator.pop(ctx, false),
                  child: const Text('Simulate failure')),
            ]),
      ),
    ),
  );
  final checkout =
      await api.mockCheckout(payment['providerOrderId'], success ?? false);
  if (checkout['success'] != true) {
    if (context.mounted)
      showInfo(context,
          'Payment failed. You can retry from the order screen; unpaid orders are cancelled after 15 minutes.');
    return null;
  }
  return api.verifyPayment(checkout);
}
