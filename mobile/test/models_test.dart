import 'package:flutter_test/flutter_test.dart';
import 'package:nimbu/core/models.dart';
import 'package:nimbu/ui/theme.dart';

void main() {
  test('user roles parse from API names', () {
    final u = AppUser.fromJson({
      'id': '1',
      'phone': '+919000000005',
      'name': 'Meera',
      'roles': ['Customer', 'Rider', 'Unknown'],
      'store': {'id': 's1', 'name': 'Nimbu Indiranagar'},
      'isActive': true,
    });
    expect(u.roles, [Role.customer, Role.rider]);
    expect(u.store!.name, 'Nimbu Indiranagar');
    expect(roleToApi(Role.storeStaff), 'StoreStaff');
  });

  test('cart reports quantity per product', () {
    final cart = Cart.fromJson({
      'items': [
        {'productId': 'p1', 'name': 'Milk', 'unit': '500 ml', 'icon': null, 'mrp': 28, 'price': 27, 'lineTotal': 54, 'quantity': 2, 'stock': 10},
      ],
      'itemCount': 2, 'subtotal': 54, 'deliveryFee': 25, 'handlingFee': 4, 'total': 83, 'freeDeliveryAbove': 199, 'hasStockIssues': false,
    });
    expect(cart.qtyOf('p1'), 2);
    expect(cart.qtyOf('nope'), 0);
  });

  test('rupees drops paise for whole amounts', () {
    expect(rupees(49), '₹49');
    expect(rupees(49.5), '₹49.50');
  });
}
