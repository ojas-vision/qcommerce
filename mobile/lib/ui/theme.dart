import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

/// Ojas brand: saffron + turmeric on warm cream (a farsan shop's colours).
class Brand {
  static const primary = Color(0xFFC2410C); // saffron, buttons and highlights
  static const primaryDark = Color(0xFF7A2410);
  static const primaryLight = Color(0xFFFFEDE0);
  static const accent = Color(0xFFFFC828); // turmeric
  static const accentLight = Color(0xFFFFF4D1);
  static const success = Color(0xFF2B8A3E);
  static const successLight = Color(0xFFE3F5E6);
  static const ink = Color(0xFF2B1A12);
  static const ink2 = Color(0xFF6B5448);
  static const ink3 = Color(0xFF9A8578);
  static const line = Color(0xFFEFE3D8);
  static const bg = Color(0xFFFFF9F3);
  static const red = Color(0xFFC8372D);

  /// The logo's tile gradient, also used for hero banners.
  static const gradient = LinearGradient(
      begin: Alignment.topLeft,
      end: Alignment.bottomRight,
      colors: [Color(0xFFFF913C), Color(0xFFD63A14)]);
}

ThemeData buildTheme() {
  final scheme = ColorScheme.fromSeed(
      seedColor: Brand.primary,
      primary: Brand.primary,
      secondary: Brand.accent,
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
        backgroundColor: Brand.primary,
        minimumSize: const Size(0, 48),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        textStyle: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        foregroundColor: Brand.primary,
        minimumSize: const Size(0, 44),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        side: const BorderSide(color: Brand.primary),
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
          borderSide: const BorderSide(color: Brand.primary, width: 1.6)),
    ),
    navigationBarTheme: const NavigationBarThemeData(
        backgroundColor: Colors.white, indicatorColor: Brand.accentLight),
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
      'OutForDelivery' => Brand.success,
      'Delivered' => Brand.success,
      'Cancelled' || 'Rejected' => Brand.red,
      _ => Brand.ink3,
    };

Color hexColor(String hex) {
  final h = hex.replaceFirst('#', '');
  return Color(int.parse(h.length == 6 ? 'FF$h' : h, radix: 16));
}
