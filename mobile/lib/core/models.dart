// Plain data classes for API responses. Kept by hand for learning; at scale generate them from /openapi/v1.json.

double _d(dynamic v) => (v as num?)?.toDouble() ?? 0;
DateTime? _date(dynamic v) =>
    v == null ? null : DateTime.parse(v as String).toLocal();

enum Role { customer, rider, storeStaff, admin }

Role? roleFromApi(String s) => switch (s) {
      'Customer' => Role.customer,
      'Rider' => Role.rider,
      'StoreStaff' => Role.storeStaff,
      'Admin' => Role.admin,
      _ => null,
    };

String roleToApi(Role r) => switch (r) {
      Role.customer => 'Customer',
      Role.rider => 'Rider',
      Role.storeStaff => 'StoreStaff',
      Role.admin => 'Admin',
    };

String roleLabel(Role r) => switch (r) {
      Role.customer => 'Shop',
      Role.rider => 'Deliver',
      Role.storeStaff => 'Store',
      Role.admin => 'Admin',
    };

class StoreRef {
  final String id;
  final String name;
  StoreRef(this.id, this.name);
  factory StoreRef.fromJson(Map<String, dynamic> j) =>
      StoreRef(j['id'], j['name']);
}

class AppUser {
  final String id;
  final String phone;
  final String? name;
  final List<Role> roles;
  final StoreRef? store;
  final bool isActive;

  AppUser(
      {required this.id,
      required this.phone,
      this.name,
      required this.roles,
      this.store,
      this.isActive = true});

  factory AppUser.fromJson(Map<String, dynamic> j) => AppUser(
        id: j['id'],
        phone: j['phone'],
        name: j['name'],
        roles: (j['roles'] as List)
            .map((r) => roleFromApi(r as String))
            .whereType<Role>()
            .toList(),
        store: j['store'] == null ? null : StoreRef.fromJson(j['store']),
        isActive: j['isActive'] ?? true,
      );

  String get displayName => (name?.isNotEmpty ?? false) ? name! : phone;
}

class Category {
  final String id, name, color;
  final String? icon;
  Category(
      {required this.id, required this.name, required this.color, this.icon});
  factory Category.fromJson(Map<String, dynamic> j) => Category(
      id: j['id'],
      name: j['name'],
      color: j['color'] ?? '#E3F4E1',
      icon: j['icon']);
}

class Product {
  final String id, categoryId, categoryName, name, unit;
  final String? description, imageUrl, icon;
  final double mrp, price;
  final int discountPercent, stock;

  Product({
    required this.id,
    required this.categoryId,
    required this.categoryName,
    required this.name,
    required this.unit,
    this.description,
    this.imageUrl,
    this.icon,
    required this.mrp,
    required this.price,
    required this.discountPercent,
    required this.stock,
  });

  factory Product.fromJson(Map<String, dynamic> j) => Product(
        id: j['id'],
        categoryId: j['categoryId'],
        categoryName: j['categoryName'],
        name: j['name'],
        unit: j['unit'],
        description: j['description'],
        imageUrl: j['imageUrl'],
        icon: j['icon'],
        mrp: _d(j['mrp']),
        price: _d(j['price']),
        discountPercent: j['discountPercent'] ?? 0,
        stock: j['stock'] ?? 0,
      );
}

class Paged<T> {
  final List<T> items;
  final int page, totalPages, total;
  Paged(this.items, this.page, this.totalPages, this.total);
  factory Paged.fromJson(
          Map<String, dynamic> j, T Function(Map<String, dynamic>) f) =>
      Paged((j['items'] as List).map((e) => f(e)).toList(), j['page'],
          j['totalPages'], j['total']);
}

class Address {
  final String id, label, line1, city, pincode;
  final String? line2;
  final double latitude, longitude;
  Address({
    required this.id,
    required this.label,
    required this.line1,
    this.line2,
    required this.city,
    required this.pincode,
    required this.latitude,
    required this.longitude,
  });
  factory Address.fromJson(Map<String, dynamic> j) => Address(
        id: j['id'],
        label: j['label'],
        line1: j['line1'],
        line2: j['line2'],
        city: j['city'],
        pincode: j['pincode'],
        latitude: _d(j['latitude']),
        longitude: _d(j['longitude']),
      );
  String get short =>
      [line1, line2].where((s) => s != null && s.isNotEmpty).join(', ');
}

class StoreInfo {
  final String id, name, address;
  final double distanceKm;
  final int etaMinutes;
  StoreInfo(
      {required this.id,
      required this.name,
      required this.address,
      required this.distanceKm,
      required this.etaMinutes});
  factory StoreInfo.fromNearest(Map<String, dynamic> j) => StoreInfo(
        id: j['store']['id'],
        name: j['store']['name'],
        address: j['store']['address'],
        distanceKm: _d(j['distanceKm']),
        etaMinutes: j['etaMinutes'],
      );
}

class CartLine {
  final String productId, name, unit;
  final String? icon;
  final double mrp, price, lineTotal;
  final int quantity, stock;
  CartLine.fromJson(Map<String, dynamic> j)
      : productId = j['productId'],
        name = j['name'],
        unit = j['unit'],
        icon = j['icon'],
        mrp = _d(j['mrp']),
        price = _d(j['price']),
        lineTotal = _d(j['lineTotal']),
        quantity = j['quantity'],
        stock = j['stock'];
}

class Cart {
  final List<CartLine> items;
  final int itemCount;
  final double subtotal, deliveryFee, handlingFee, total, freeDeliveryAbove;
  final bool hasStockIssues;
  Cart.fromJson(Map<String, dynamic> j)
      : items = (j['items'] as List).map((e) => CartLine.fromJson(e)).toList(),
        itemCount = j['itemCount'],
        subtotal = _d(j['subtotal']),
        deliveryFee = _d(j['deliveryFee']),
        handlingFee = _d(j['handlingFee']),
        total = _d(j['total']),
        freeDeliveryAbove = _d(j['freeDeliveryAbove']),
        hasStockIssues = j['hasStockIssues'] ?? false;
  Cart.empty()
      : items = const [],
        itemCount = 0,
        subtotal = 0,
        deliveryFee = 0,
        handlingFee = 0,
        total = 0,
        freeDeliveryAbove = 199,
        hasStockIssues = false;

  int qtyOf(String productId) {
    for (final l in items) {
      if (l.productId == productId) return l.quantity;
    }
    return 0;
  }
}

class OrderSummary {
  final String id,
      orderNumber,
      status,
      slotType,
      paymentMethod,
      paymentStatus,
      storeName,
      storeId,
      addressText;
  final String? customerName, riderId, riderName;
  final double total;
  final int itemCount;
  final DateTime createdAt;
  final DateTime? scheduledFor;

  OrderSummary.fromJson(Map<String, dynamic> j)
      : id = j['id'],
        orderNumber = j['orderNumber'],
        status = j['status'],
        slotType = j['slotType'],
        paymentMethod = j['paymentMethod'],
        paymentStatus = j['paymentStatus'],
        storeName = j['storeName'],
        storeId = j['storeId'],
        addressText = j['addressText'],
        customerName = j['customerName'],
        riderId = j['riderId'],
        riderName = j['riderName'],
        total = _d(j['total']),
        itemCount = j['itemCount'],
        createdAt = _date(j['createdAt'])!,
        scheduledFor = _date(j['scheduledFor']);
}

class Person {
  final String id, phone;
  final String? name;
  Person.fromJson(Map<String, dynamic> j)
      : id = j['id'],
        phone = j['phone'],
        name = j['name'];
  String get display => (name?.isNotEmpty ?? false) ? name! : phone;
}

class OrderItem {
  final String productId, productName, unit;
  final String? icon;
  final double unitPrice, lineTotal;
  final int quantity;
  OrderItem.fromJson(Map<String, dynamic> j)
      : productId = j['productId'],
        productName = j['productName'],
        unit = j['unit'],
        icon = j['icon'],
        unitPrice = _d(j['unitPrice']),
        lineTotal = _d(j['lineTotal']),
        quantity = j['quantity'];
}

class OrderEventItem {
  final String status;
  final String? note;
  final DateTime at;
  OrderEventItem.fromJson(Map<String, dynamic> j)
      : status = j['status'],
        note = j['note'],
        at = _date(j['at'])!;
}

class Order {
  final String id,
      orderNumber,
      status,
      slotType,
      addressText,
      paymentMethod,
      paymentStatus;
  final String? deliveryCode, cancelReason;
  final double subtotal,
      deliveryFee,
      handlingFee,
      total,
      deliveryLatitude,
      deliveryLongitude;
  final double? riderLatitude, riderLongitude;
  final Person customer;
  final Person? rider;
  final String storeName, storeAddress;
  final double storeLatitude, storeLongitude;
  final int itemCount;
  final List<OrderItem> items;
  final List<OrderEventItem> history;
  final DateTime createdAt;
  final DateTime? scheduledFor, deliveredAt;

  Order.fromJson(Map<String, dynamic> j)
      : id = j['id'],
        orderNumber = j['orderNumber'],
        status = j['status'],
        slotType = j['slotType'],
        addressText = j['addressText'],
        paymentMethod = j['paymentMethod'],
        paymentStatus = j['paymentStatus'],
        deliveryCode = j['deliveryCode'],
        cancelReason = j['cancelReason'],
        subtotal = _d(j['subtotal']),
        deliveryFee = _d(j['deliveryFee']),
        handlingFee = _d(j['handlingFee']),
        total = _d(j['total']),
        deliveryLatitude = _d(j['deliveryLatitude']),
        deliveryLongitude = _d(j['deliveryLongitude']),
        riderLatitude = (j['riderLatitude'] as num?)?.toDouble(),
        riderLongitude = (j['riderLongitude'] as num?)?.toDouble(),
        customer = Person.fromJson(j['customer']),
        rider = j['rider'] == null ? null : Person.fromJson(j['rider']),
        storeName = j['store']['name'],
        storeAddress = j['store']['address'],
        storeLatitude = _d(j['store']['latitude']),
        storeLongitude = _d(j['store']['longitude']),
        itemCount = j['itemCount'],
        items = (j['items'] as List).map((e) => OrderItem.fromJson(e)).toList(),
        history = (j['history'] as List)
            .map((e) => OrderEventItem.fromJson(e))
            .toList(),
        createdAt = _date(j['createdAt'])!,
        scheduledFor = _date(j['scheduledFor']),
        deliveredAt = _date(j['deliveredAt']);

  bool get isFinal =>
      const ['Delivered', 'Cancelled', 'Rejected'].contains(status);
}

class InventoryRow {
  final String productId, productName, categoryName, unit;
  final String? icon;
  final double price;
  final int quantity;
  InventoryRow.fromJson(Map<String, dynamic> j)
      : productId = j['productId'],
        productName = j['productName'],
        categoryName = j['categoryName'],
        unit = j['unit'],
        icon = j['icon'],
        price = _d(j['price']),
        quantity = j['quantity'];
}

class RiderStatusInfo {
  final bool isOnline;
  final OrderSummary? activeOrder;
  final int deliveredToday;
  RiderStatusInfo.fromJson(Map<String, dynamic> j)
      : isOnline = j['isOnline'],
        activeOrder = j['activeOrder'] == null
            ? null
            : OrderSummary.fromJson(j['activeOrder']),
        deliveredToday = j['deliveredToday'];
}
