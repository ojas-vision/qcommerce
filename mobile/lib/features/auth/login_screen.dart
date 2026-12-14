import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../core/session.dart';
import '../../ui/theme.dart';
import '../../ui/widgets.dart';

/// Phone number → OTP. New numbers become customers; staff and riders get their roles from an admin.
class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key});
  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final _phone = TextEditingController();
  final _code = TextEditingController();
  final _name = TextEditingController();
  bool _codeSent = false;
  bool _busy = false;
  String? _devCode;

  static const _demo = [
    ('Customer', '9000000004'),
    ('Rider', '9000000003'),
    ('Store staff', '9000000002'),
    ('Admin', '9000000001'),
    ('Customer + Rider', '9000000005'),
  ];

  Future<void> _send() async {
    setState(() => _busy = true);
    try {
      final dev = await context.read<Session>().requestOtp(_phone.text.trim());
      setState(() {
        _codeSent = true;
        _devCode = dev;
        if (dev != null) _code.text = dev;
      });
    } catch (e) {
      if (mounted) showError(context, e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _verify() async {
    setState(() => _busy = true);
    try {
      await context.read<Session>().verifyOtp(
          _phone.text.trim(), _code.text.trim(),
          name: _name.text.trim().isEmpty ? null : _name.text.trim());
    } catch (e) {
      if (mounted) showError(context, e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: ListView(
            padding: const EdgeInsets.fromLTRB(24, 48, 24, 24),
            children: [
              const Row(children: [
                OjasLogo(size: 64),
                SizedBox(width: 14),
                Text('Ojas',
                    style: TextStyle(
                        fontSize: 34,
                        fontWeight: FontWeight.w900,
                        color: Brand.primary,
                        letterSpacing: -0.5)),
              ]),
              const SizedBox(height: 20),
              const Text('Fresh farsan in minutes.',
                  style: TextStyle(
                      fontSize: 30,
                      fontWeight: FontWeight.w900,
                      letterSpacing: -.8,
                      height: 1.1)),
              const SizedBox(height: 6),
              const Text(
                  'One app to shop, deliver, run a store or the whole business.',
                  style: TextStyle(color: Brand.ink2, fontSize: 15)),
              const SizedBox(height: 28),
              if (!_codeSent) ...[
                TextField(
                  controller: _phone,
                  keyboardType: TextInputType.phone,
                  inputFormatters: [
                    FilteringTextInputFormatter.digitsOnly,
                    LengthLimitingTextInputFormatter(10)
                  ],
                  decoration: const InputDecoration(
                      labelText: 'Mobile number', prefixText: '+91  '),
                  onChanged: (_) => setState(() {}),
                ),
                const SizedBox(height: 14),
                FilledButton(
                    onPressed: _busy || _phone.text.length < 10 ? null : _send,
                    child: Text(_busy ? 'Sending…' : 'Get OTP')),
                const SizedBox(height: 28),
                const Text('Demo accounts',
                    style: TextStyle(
                        fontWeight: FontWeight.w700, color: Brand.ink2)),
                const SizedBox(height: 6),
                Wrap(spacing: 8, runSpacing: 6, children: [
                  for (final d in _demo)
                    ActionChip(
                      label: Text(d.$1),
                      onPressed: () {
                        _phone.text = d.$2;
                        _send();
                      },
                    ),
                ]),
              ] else ...[
                Text('Enter the code sent to +91 ${_phone.text}',
                    style: const TextStyle(fontWeight: FontWeight.w600)),
                if (_devCode != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text('Development mode: your code is $_devCode',
                        style: const TextStyle(color: Brand.primary)),
                  ),
                const SizedBox(height: 14),
                TextField(
                  controller: _code,
                  keyboardType: TextInputType.number,
                  maxLength: 6,
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                      fontSize: 26,
                      letterSpacing: 12,
                      fontWeight: FontWeight.w800),
                  decoration: const InputDecoration(
                      counterText: '', hintText: '••••••'),
                ),
                const SizedBox(height: 10),
                TextField(
                    controller: _name,
                    decoration: const InputDecoration(
                        labelText: 'Your name (new users)')),
                const SizedBox(height: 14),
                FilledButton(
                    onPressed: _busy ? null : _verify,
                    child: Text(_busy ? 'Checking…' : 'Continue')),
                TextButton(
                    onPressed: () => setState(() => _codeSent = false),
                    child: const Text('Change number')),
              ],
            ]),
      ),
    );
  }
}
