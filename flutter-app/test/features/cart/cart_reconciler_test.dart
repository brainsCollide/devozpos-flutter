import 'package:flutter_test/flutter_test.dart';

import 'package:devoz_pos/features/cart/application/cart_reconciler.dart';

import '../../support/fixtures.dart';
import '../../support/phase2_support.dart';

void main() {
  late Phase2Env env;

  setUp(() async {
    env = Phase2Env.create();
    await env.seed();
  });

  tearDown(() => env.close());

  test('leaves an up-to-date cart untouched', () async {
    final cart = await env.sampleCart();
    final result = await CartReconciler(env.catalog).reconcile(cart);
    expect(result.changed, isFalse);
    expect(result.cart.subtotal, cart.subtotal);
    expect(result.cart.lines.map((l) => l.qty), cart.lines.map((l) => l.qty));
    expect(result.cart.lines.first.note, 'less sugar');
  });

  test('re-prices lines after the catalog changed and reports it', () async {
    final cart = await env.sampleCart(coffeeQty: 1, withShot: false, withTea: false);
    await env.seed(mutate: (json) {
      ((json['products'] as List).first as Map<String, dynamic>)['price'] = 22000;
      return json;
    });
    final result = await CartReconciler(env.catalog).reconcile(cart);
    expect(result.changed, isTrue);
    expect(result.cart.lines.single.basePrice, 22000);
    expect(result.cart.subtotal, 27000);
  });

  test('drops products that were deactivated or removed', () async {
    final cart = await env.sampleCart();
    await env.seed(mutate: (json) {
      for (final p in json['products'] as List) {
        if ((p as Map)['id'] == teaProductId) p['active'] = false;
      }
      return json;
    });
    final result = await CartReconciler(env.catalog).reconcile(cart);
    expect(result.cart.lines.map((l) => l.productId), [coffeeProductId]);
    expect(result.messages.single, contains('Teh Tarik'));
  });

  test('drops a line whose modifier selection is no longer valid', () async {
    final cart = await env.sampleCart(withTea: false);
    await env.seed(mutate: (json) {
      for (final m in json['modifiers'] as List) {
        if ((m as Map)['id'] == 'mod-shot') m['active'] = false;
      }
      return json;
    });
    final result = await CartReconciler(env.catalog).reconcile(cart);
    expect(result.cart.isEmpty, isTrue);
    expect(result.messages.single, contains('Kopi Susu'));
  });
}
