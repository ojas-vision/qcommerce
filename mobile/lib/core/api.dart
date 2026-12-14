import 'models.dart';
import 'session.dart';

/// Typed calls to the Nimbu API, grouped by role.
class Api {
  final Session s;
  Api(this.s);

  // ── Catalogue (public) ──
  Future<List<Category>> categories() async =>
      (await s.get('/api/catalog/categories') as List)
          .map((e) => Category.fromJson(e))
          .toList();

  Future<Paged<Product>> products(
          {String? categoryId,
          String? search,
          String? storeId,
          int page = 1,
          int pageSize = 30}) async =>
      Paged.fromJson(
          await s.get('/api/catalog/products', {
            'categoryId': categoryId,
            'search': search,
            'storeId': storeId,
            'page': page,
            'pageSize': pageSize
          }),
          Product.fromJson);

  Future<StoreInfo> nearestStore(double lat, double lng) async =>
      StoreInfo.fromNearest(
          await s.get('/api/stores/nearest', {'lat': lat, 'lng': lng}));

  // ── Customer ──
  Future<List<Address>> addresses() async =>
      (await s.get('/api/addresses') as List)
          .map((e) => Address.fromJson(e))
          .toList();
  Future<Address> addAddress(Map<String, dynamic> body) async =>
      Address.fromJson(await s.post('/api/addresses', body));

  Future<Cart> cart(String? storeId) async =>
      Cart.fromJson(await s.get('/api/cart', {'storeId': storeId}));
  Future<Cart> setCartItem(String productId, int qty, String? storeId) async =>
      Cart.fromJson(await s.put('/api/cart/items',
          {'productId': productId, 'quantity': qty}, {'storeId': storeId}));

  Future<Order> placeOrder(
          {required String addressId,
          required String slotType,
          DateTime? scheduledFor,
          required String paymentMethod}) async =>
      Order.fromJson(await s.post('/api/orders', {
        'addressId': addressId,
        'slotType': slotType,
        'scheduledFor': scheduledFor?.toUtc().toIso8601String(),
        'paymentMethod': paymentMethod,
      }));

  Future<Paged<OrderSummary>> myOrders({int page = 1}) async => Paged.fromJson(
      await s.get('/api/orders', {'page': page, 'pageSize': 20}),
      OrderSummary.fromJson);
  Future<Order> order(String id) async =>
      Order.fromJson(await s.get('/api/orders/$id'));
  Future<Order> cancelOrder(String id, String reason) async => Order.fromJson(
      await s.post('/api/orders/$id/cancel', {'reason': reason}));

  // Mock Razorpay: create gateway order → "checkout" → verify signature.
  Future<Map<String, dynamic>> createPayment(String orderId) async =>
      await s.post('/api/payments/orders/$orderId');
  Future<Map<String, dynamic>> mockCheckout(
          String providerOrderId, bool success) async =>
      await s.post(
          '/api/payments/mock-checkout/$providerOrderId', {'success': success});
  Future<Order> verifyPayment(Map<String, dynamic> checkout) async =>
      Order.fromJson(await s.post('/api/payments/verify', {
        'providerOrderId': checkout['providerOrderId'],
        'providerPaymentId': checkout['providerPaymentId'],
        'signature': checkout['signature'],
      }));

  // ── Rider ──
  Future<RiderStatusInfo> riderStatus() async =>
      RiderStatusInfo.fromJson(await s.get('/api/rider/status'));
  Future<RiderStatusInfo> setOnline(bool online) async =>
      RiderStatusInfo.fromJson(
          await s.put('/api/rider/status', {'isOnline': online}));
  Future<List<OrderSummary>> availableOrders() async =>
      (await s.get('/api/rider/available') as List)
          .map((e) => OrderSummary.fromJson(e))
          .toList();
  Future<Paged<OrderSummary>> myDeliveries({String? status}) async =>
      Paged.fromJson(
          await s.get('/api/rider/orders', {'status': status, 'pageSize': 30}),
          OrderSummary.fromJson);
  Future<Order> claim(String id) async =>
      Order.fromJson(await s.post('/api/rider/orders/$id/claim'));
  Future<Order> pickUp(String id) async =>
      Order.fromJson(await s.post('/api/rider/orders/$id/pickup'));
  Future<Order> deliver(String id, String code) async => Order.fromJson(
      await s.post('/api/rider/orders/$id/deliver', {'deliveryCode': code}));
  Future<void> sendLocation(double lat, double lng) async =>
      s.post('/api/rider/location', {'latitude': lat, 'longitude': lng});

  // ── Store staff ──
  Future<List<OrderSummary>> storeQueue() async => Paged.fromJson(
          await s
              .get('/api/store/orders', {'status': 'active', 'pageSize': 100}),
          OrderSummary.fromJson)
      .items;
  Future<Order> storeAction(String id, String action, {String? reason}) async =>
      Order.fromJson(await s.post('/api/store/orders/$id/$action',
          action == 'reject' ? {'reason': reason} : {}));
  Future<Paged<InventoryRow>> inventory(
          {String? search, bool lowOnly = false}) async =>
      Paged.fromJson(
          await s.get('/api/store/inventory',
              {'search': search, 'lowStockOnly': lowOnly, 'pageSize': 100}),
          InventoryRow.fromJson);
  Future<InventoryRow> adjustStock(String productId, int delta) async =>
      InventoryRow.fromJson(await s
          .post('/api/store/inventory/$productId/adjust', {'delta': delta}));

  // ── Admin ──
  Future<Map<String, dynamic>> dashboard() async =>
      await s.get('/api/admin/dashboard');
  Future<Paged<AppUser>> users({String? search}) async => Paged.fromJson(
      await s.get('/api/admin/users', {'search': search, 'pageSize': 50}),
      AppUser.fromJson);
  Future<List<StoreRef>> stores() async =>
      (await s.get('/api/admin/stores') as List)
          .map((e) => StoreRef.fromJson(e))
          .toList();
  Future<AppUser> setRoles(
          String userId, List<Role> roles, String? storeId) async =>
      AppUser.fromJson(await s.put('/api/admin/users/$userId/roles',
          {'roles': roles.map(roleToApi).toList(), 'storeId': storeId}));
}
