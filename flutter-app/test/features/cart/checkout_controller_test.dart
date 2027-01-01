import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:devoz_pos/app/data_providers.dart';
import 'package:devoz_pos/app/providers.dart';
import 'package:devoz_pos/core/database/app_database.dart';
import 'package:devoz_pos/features/cart/application/cart_controller.dart';
import 'package:devoz_pos/features/cart/application/checkout_controller.dart';
import 'package:devoz_pos/features/cart/domain/cart.dart';
import 'package:devoz_pos/features/orders/domain/order_models.dart';

import '../../support/fixtures.dart';
import '../../support/phase2_support.dart';

void main() {
  late AppDatabase db;
  late Phase2Env env;
  late ProviderContainer container;

  Future<void> selectCashier(String id, String name, String role) {
    return container.read(cashierRepositoryProvider).select(employeeId: id, name: name, role: role);
  }

  Future<void> fillCart() async {
    final cart = await env.sampleCart();
    for (final line in cart.lines) {
      container.read(cartControllerProvider.notifier).addLine(line);
    }
  }

  Future<int> orderCount() async {
    final row = await db.customSelect('SELECT COUNT(*) AS c FROM orders').getSingle();
    return row.read<int>('c');
  }

  setUp(() async {
    db = openMemoryDatabase();
    env = Phase2Env.create(database: db);
    await env.seed();
    container = ProviderContainer(
      overrides: [
        appDatabaseProvider.overrideWithValue(db),
        clockProvider.overrideWithValue(() => fixedNow),
        uuidProvider.overrideWithValue(SequentialUuids(5000)),
        currentDeviceIdProvider.overrideWithValue(deviceId),
      ],
    );
    addTearDown(container.dispose);
    addTearDown(db.close);
  });

  group('CartController', () {
    test('add, increment, decrement, note and remove work through the provider', () async {
      final notifier = container.read(cartControllerProvider.notifier);
      final cart = await env.sampleCart(coffeeQty: 1, withTea: false, withShot: false, note: null);
      notifier.addLine(cart.lines.single);
      final key = container.read(cartControllerProvider).lines.single.key;

      notifier.increment(key);
      expect(container.read(cartControllerProvider).lines.single.qty, 2);
      notifier.decrement(key);
      notifier.setNote(key, 'dingin');
      expect(container.read(cartControllerProvider).lines.single.note, 'dingin');
      notifier.remove(container.read(cartControllerProvider).lines.single.key);
      expect(container.read(cartControllerProvider).isEmpty, isTrue);
    });

    test('refreshFromCatalog re-prices lines and reports the change', () async {
      await fillCart();
      await env.seed(mutate: (json) {
        ((json['products'] as List).first as Map<String, dynamic>)['price'] = 22000;
        return json;
      });
      final messages = await container.read(cartControllerProvider.notifier).refreshFromCatalog();
      expect(messages, isNotEmpty);
      expect(container.read(cartControllerProvider).lines.first.basePrice, 22000);
    });
  });

  group('CheckoutController', () {
    test('a valid cart becomes a stored order, the cart empties and the draft id rotates', () async {
      await selectCashier(kasirId, 'Sari', 'kasir');
      await fillCart();
      final before = container.read(checkoutControllerProvider).draftOrderId;

      final placed = await container.read(checkoutControllerProvider.notifier).submit();

      expect(placed, isNotNull);
      expect(placed!.order.id, before, reason: 'the draft id is the order id');
      expect(placed.order.employeeId, kasirId);
      expect(container.read(cartControllerProvider).isEmpty, isTrue);
      final state = container.read(checkoutControllerProvider);
      expect(state.draftOrderId, isNot(before));
      expect(state.placedOrderId, placed.order.id);
      expect(state.submitting, isFalse);
      expect(await orderCount(), 1);
    });

    test('Pelayan may create orders', () async {
      await selectCashier(pelayanId, 'Andi', 'pelayan');
      await fillCart();
      expect(await container.read(checkoutControllerProvider.notifier).submit(), isNotNull);
    });

    test('without a selected employee nothing is stored and the cart is kept', () async {
      await fillCart();
      final placed = await container.read(checkoutControllerProvider.notifier).submit();
      expect(placed, isNull);
      expect(container.read(checkoutControllerProvider).errorMessage, contains('kasir'));
      expect(container.read(cartControllerProvider).isNotEmpty, isTrue);
      expect(await orderCount(), 0);
    });

    test('catalog drift is reported as issues; the cart and the draft id are kept for the retry', () async {
      await selectCashier(kasirId, 'Sari', 'kasir');
      await fillCart();
      final draft = container.read(checkoutControllerProvider).draftOrderId;
      await env.seed(mutate: (json) {
        ((json['products'] as List).first as Map<String, dynamic>)['price'] = 22000;
        return json;
      });

      expect(await container.read(checkoutControllerProvider.notifier).submit(), isNull);
      final state = container.read(checkoutControllerProvider);
      expect(state.issues, isNotEmpty);
      expect(state.issues.any((i) => i.lineKey != null), isTrue);
      expect(state.draftOrderId, draft);
      expect(container.read(cartControllerProvider).isNotEmpty, isTrue);

      await container.read(cartControllerProvider.notifier).refreshFromCatalog();
      container.read(checkoutControllerProvider.notifier).clearMessages();
      final placed = await container.read(checkoutControllerProvider.notifier).submit();
      expect(placed, isNotNull);
      expect(placed!.order.subtotal, 2 * (22000 + 12000) + 15000);
      expect(await orderCount(), 1);
    });

    test('switching to takeaway clears the table and the order is stored without one', () async {
      await selectCashier(kasirId, 'Sari', 'kasir');
      await fillCart();
      final notifier = container.read(checkoutControllerProvider.notifier);
      notifier.setTable('table-1');
      expect(container.read(checkoutControllerProvider).tableId, 'table-1');
      notifier.setOrderType(OrderType.takeaway);
      expect(container.read(checkoutControllerProvider).tableId, isNull);

      final placed = await notifier.submit();
      expect(placed!.order.orderType, 'takeaway');
      expect(placed.order.tableId, isNull);
    });

    test('pressing save twice at once stores one order', () async {
      await selectCashier(kasirId, 'Sari', 'kasir');
      await fillCart();
      final notifier = container.read(checkoutControllerProvider.notifier);
      final results = await Future.wait([notifier.submit(), notifier.submit()]);
      expect(results.where((r) => r != null), hasLength(1));
      expect(await orderCount(), 1);
    });

    test('an empty cart is rejected with a message', () async {
      await selectCashier(kasirId, 'Sari', 'kasir');
      expect(await container.read(checkoutControllerProvider.notifier).submit(), isNull);
      expect(container.read(checkoutControllerProvider).issues, isNotEmpty);
    });
  });

  test('the cart model stays separate per configuration after round trips through the provider', () async {
    final notifier = container.read(cartControllerProvider.notifier);
    final coffee = (await env.catalog.loadProductConfiguration(coffeeProductId))!;
    notifier.addLine(coffee.buildLine(selectedModifierIds: ['mod-large']));
    notifier.addLine(coffee.buildLine(selectedModifierIds: ['mod-large', 'mod-shot']));
    notifier.addLine(coffee.buildLine(selectedModifierIds: ['mod-large']));
    final Cart cart = container.read(cartControllerProvider);
    expect(cart.lines, hasLength(2));
    expect(cart.itemCount, 3);
  });
}
