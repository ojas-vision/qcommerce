import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../ui/theme.dart';
import '../../ui/widgets.dart';
import 'shop_state.dart';

/// Bottom sheet listing saved addresses, plus "add new".
Future<void> showAddressPicker(BuildContext context) {
  return showModalBottomSheet(
    context: context,
    showDragHandle: true,
    builder: (ctx) {
      final shop = ctx.watch<ShopState>();
      return SafeArea(
        child: ListView(
            shrinkWrap: true,
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
            children: [
              const Text('Deliver to',
                  style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
              const SizedBox(height: 8),
              for (final a in shop.addresses)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(a.label.toLowerCase() == 'work'
                      ? Icons.work_outline
                      : Icons.home_outlined),
                  title: Text(a.label,
                      style: const TextStyle(fontWeight: FontWeight.w700)),
                  subtitle: Text('${a.short}, ${a.city} ${a.pincode}'),
                  trailing: a.id == shop.address?.id
                      ? const Icon(Icons.check_circle, color: Brand.green)
                      : null,
                  onTap: () async {
                    Navigator.pop(ctx);
                    await shop.selectAddress(a);
                  },
                ),
              const SizedBox(height: 8),
              OutlinedButton.icon(
                icon: const Icon(Icons.add_location_alt_outlined),
                label: const Text('Add a new address'),
                onPressed: () {
                  Navigator.pop(ctx);
                  Navigator.push(
                      context,
                      MaterialPageRoute(
                          builder: (_) => const AddressFormScreen()));
                },
              ),
            ]),
      );
    },
  );
}

/// Demo locations, because the dev build has no GPS/maps plugin. Add `geolocator` + a map picker for real devices.
const _demoSpots = [
  ('Koramangala 5th Block', 12.9348, 77.6189, '560095'),
  ('HSR Layout', 12.9116, 77.6389, '560102'),
  ('Indiranagar', 12.9784, 77.6408, '560038'),
  ('Whitefield (not served)', 12.9698, 77.7500, '560066'),
];

class AddressFormScreen extends StatefulWidget {
  const AddressFormScreen({super.key});
  @override
  State<AddressFormScreen> createState() => _AddressFormScreenState();
}

class _AddressFormScreenState extends State<AddressFormScreen> {
  final _form = GlobalKey<FormState>();
  final _line1 = TextEditingController();
  final _line2 = TextEditingController();
  final _city = TextEditingController(text: 'Bengaluru');
  final _pincode = TextEditingController();
  String _label = 'Home';
  int _spot = 0;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _pincode.text = _demoSpots[0].$4;
  }

  Future<void> _save() async {
    if (!_form.currentState!.validate()) return;
    setState(() => _saving = true);
    final spot = _demoSpots[_spot];
    try {
      await context.read<ShopState>().addAddress({
        'label': _label,
        'line1': _line1.text.trim(),
        'line2': _line2.text.trim().isEmpty ? '${spot.$1}' : _line2.text.trim(),
        'city': _city.text.trim(),
        'pincode': _pincode.text.trim(),
        'latitude': spot.$2,
        'longitude': spot.$3,
      });
      if (mounted) Navigator.pop(context);
    } catch (e) {
      if (mounted) showError(context, e);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('New address')),
      body: Form(
        key: _form,
        child: ListView(padding: const EdgeInsets.all(16), children: [
          const Text('Area (demo location)',
              style: TextStyle(fontWeight: FontWeight.w700)),
          const SizedBox(height: 6),
          Wrap(spacing: 8, runSpacing: 4, children: [
            for (var i = 0; i < _demoSpots.length; i++)
              ChoiceChip(
                label: Text(_demoSpots[i].$1),
                selected: _spot == i,
                onSelected: (_) => setState(() {
                  _spot = i;
                  _pincode.text = _demoSpots[i].$4;
                }),
              ),
          ]),
          const SizedBox(height: 16),
          SegmentedButton<String>(
            segments: const [
              ButtonSegment(
                  value: 'Home',
                  label: Text('Home'),
                  icon: Icon(Icons.home_outlined)),
              ButtonSegment(
                  value: 'Work',
                  label: Text('Work'),
                  icon: Icon(Icons.work_outline)),
              ButtonSegment(
                  value: 'Other',
                  label: Text('Other'),
                  icon: Icon(Icons.place_outlined)),
            ],
            selected: {_label},
            onSelectionChanged: (s) => setState(() => _label = s.first),
          ),
          const SizedBox(height: 16),
          TextFormField(
            controller: _line1,
            decoration:
                const InputDecoration(labelText: 'Flat / house no., building'),
            validator: (v) => (v == null || v.trim().length < 3)
                ? 'Enter your house or flat details'
                : null,
          ),
          const SizedBox(height: 12),
          TextFormField(
              controller: _line2,
              decoration: const InputDecoration(
                  labelText: 'Street / landmark (optional)')),
          const SizedBox(height: 12),
          Row(children: [
            Expanded(
                child: TextFormField(
                    controller: _city,
                    decoration: const InputDecoration(labelText: 'City'))),
            const SizedBox(width: 12),
            Expanded(
              child: TextFormField(
                controller: _pincode,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(labelText: 'Pincode'),
                validator: (v) =>
                    RegExp(r'^\d{6}$').hasMatch(v ?? '') ? null : '6 digits',
              ),
            ),
          ]),
          const SizedBox(height: 24),
          FilledButton(
              onPressed: _saving ? null : _save,
              child: Text(_saving ? 'Saving…' : 'Save address')),
        ]),
      ),
    );
  }
}
