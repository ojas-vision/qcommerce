import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

/// Nimbu brand: leaf green + lime yellow on warm off-white.
class Brand {
  static const green = Color(0xFF0B6B3A);
  static const greenDark = Color(0xFF063D22);
  static const greenLight = Color(0xFFE3F4E8);
  static const lime = Color(0xFFFFD23F);
  static const limeLight = Color(0xFFFFF6CC);
  static const ink = Color(0xFF14231B);
  static const ink2 = Color(0xFF4A5A50);
  static const ink3 = Color(0xFF7C8A81);
  static const line = Color(0xFFE4E8E1);
  static const bg = Color(0xFFF6F7F2);
  static const red = Color(0xFFC8372D);
}

ThemeData buildTheme() {
  final scheme = ColorScheme.fromSeed(
      seedColor: Brand.green,
      primary: Brand.green,
      secondary: Brand.lime,
      surface: Colors.white);
  return ThemeData(
    useMaterial3: true,
    colorScheme: scheme,
    scaffoldBackgroundColor: Brand.bg,
    appBarTheme: const AppBarTheme(
        backgroundColor: Brand.bg,
        foregroundColor: Brand.ink,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false),
    cardTheme: CardTheme(
      color: Colors.white,
      elevation: 0,
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: const BorderSide(color: Brand.line)),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: Brand.green,
        minimumSize: const Size(0, 48),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        textStyle: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        foregroundColor: Brand.green,
        minimumSize: const Size(0, 44),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        side: const BorderSide(color: Brand.green),
      ),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: Colors.white,
      border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: Brand.line)),
      enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: Brand.line)),
      focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: Brand.green, width: 1.6)),
    ),
    navigationBarTheme: const NavigationBarThemeData(
        backgroundColor: Colors.white, indicatorColor: Brand.limeLight),
    chipTheme: const ChipThemeData(side: BorderSide(color: Brand.line)),
  );
}

final _inr =
    NumberFormat.currency(locale: 'en_IN', symbol: '₹', decimalDigits: 0);
final _inr2 =
    NumberFormat.currency(locale: 'en_IN', symbol: '₹', decimalDigits: 2);

/// ₹49 for whole amounts, ₹49.50 otherwise.
String rupees(double v) =>
    v == v.roundToDouble() ? _inr.format(v) : _inr2.format(v);

String timeLabel(DateTime d) => DateFormat('d MMM, h:mm a').format(d);

const statusLabels = {
  'PendingPayment': 'Awaiting payment',
  'Placed': 'Order placed',
  'Accepted': 'Store accepted',
  'Packing': 'Packing your items',
  'ReadyForPickup': 'Packed, rider on the way to store',
  'OutForDelivery': 'Out for delivery',
  'Delivered': 'Delivered',
  'Cancelled': 'Cancelled',
  'Rejected': 'Rejected by store',
};

Color statusColor(String s) => switch (s) {
      'Placed' => const Color(0xFFB7791F),
      'Accepted' => const Color(0xFF2563A8),
      'Packing' => const Color(0xFF6B46C1),
      'ReadyForPickup' => const Color(0xFF8A6A00),
      'OutForDelivery' => Brand.green,
      'Delivered' => Brand.green,
      'Cancelled' || 'Rejected' => Brand.red,
      _ => Brand.ink3,
    };

Color hexColor(String hex) {
  final h = hex.replaceFirst('#', '');
  return Color(int.parse(h.length == 6 ? 'FF$h' : h, radix: 16));
}
