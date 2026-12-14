import 'package:flutter/foundation.dart';

import '../../core/api.dart';
import '../../core/models.dart';
import '../../core/session.dart';

/// Customer's shopping context: delivery address → the dark store that serves it → server-side cart.
class ShopState extends ChangeNotifier {
  final Api api;
  ShopState(this.api);

  List<Address> addresses = [];
  Address? address;
  StoreInfo? store;
  String? storeError; // e.g. "we don't deliver here yet"
  Cart cart = Cart.empty();
  bool loading = true;

  Future<void> init() async {
    loading = true;
    notifyListeners();
    try {
      addresses = await api.addresses();
      if (addresses.isNotEmpty) {
        await selectAddress(address == null
            ? addresses.first
            : addresses.firstWhere((a) => a.id == address!.id,
                orElse: () => addresses.first));
      } else {
        cart = await api.cart(null);
      }
    } finally {
      loading = false;
      notifyListeners();
    }
  }

  Future<void> selectAddress(Address a) async {
    address = a;
    storeError = null;
    try {
      store = await api.nearestStore(a.latitude, a.longitude);
    } on ApiException catch (e) {
      store = null;
      storeError = e.message;
    }
    cart = await api.cart(store?.id);
    notifyListeners();
  }

  Future<void> addAddress(Map<String, dynamic> body) async {
    final a = await api.addAddress(body);
    addresses = [a, ...addresses];
    await selectAddress(a);
  }

  /// The server returns the whole cart with fresh totals and stock, so the UI never computes prices itself.
  Future<void> setQty(Product p, int qty) => setQtyById(p.id, qty);

  Future<void> setQtyById(String productId, int qty) async {
    try {
      cart = await api.setCartItem(productId, qty, store?.id);
    } finally {
      notifyListeners();
    }
  }

  Future<void> refreshCart() async {
    cart = await api.cart(store?.id);
    notifyListeners();
  }

  void reset() {
    addresses = [];
    address = null;
    store = null;
    cart = Cart.empty();
    loading = true;
  }
}
