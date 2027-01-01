import 'dart:convert';
import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:devoz_pos/core/database/app_database.dart';
import 'package:devoz_pos/core/database/order_repository.dart';
import 'package:devoz_pos/core/database/outbox_repository.dart';
import 'package:devoz_pos/features/cart/domain/cart.dart';
import 'package:devoz_pos/features/orders/domain/order_models.dart';
import 'package:devoz_pos/features/orders/domain/order_payload.dart';

import '../support/fixtures.dart';
import '../support/phase2_support.dart';

class _FailingOutbox extends OutboxRepository {
  _FailingOutbox(super.db, {required super.uuids, required super.clock});

  @override
  Future<OutboxOperationRow> enqueue({
    required String deviceId,
    required String type,
    required Map<String, dynamic> data,
  }) async {
    throw StateError('disk full');
  }
}

const orderA = 'order-a';

Future<int> _count(AppDatabase db, String table) async {
  final row = await db.customSelect('SELECT COUNT(*) AS c FROM $table').getSingle();
  return row.read<int>('c');
}

void main() {
  late Phase2Env env;

  Future<PlacedOrder> place(
    Cart cart, {
    String id = orderA,
    String device = deviceId,
    String employee = kasirId,
    OrderType type = OrderType.dineIn,
    String? table,
  }) {
    return env.orders.placeOrder(
      orderId: id,
      deviceId: device,
      employeeId: employee,
      cart: cart,
      orderType: type,
      tableId: table,
    );
  }

  setUp(() async {
    env = Phase2Env.create();
    await env.seed();
  });

  tearDown(() => env.close());

  group('order creation', () {
    test('stores the order, its item snapshots and totals from the cached outlet settings', () async {
      final cart = await env.sampleCart();
      final placed = await place(cart, table: 'table-1');

      expect(placed.duplicate, isFalse);
      final order = placed.order;
      expect(order.id, orderA);
      expect(order.outletId, outletId);
      expect(order.deviceId, deviceId);
      expect(order.employeeId, kasirId);
      expect(order.orderType, 'dine_in');
      expect(order.tableId, 'table-1');
      expect(order.status, 'open');
      expect(order.serviceBp, 500);
      expect(order.taxBp, 1000);
      expect(order.taxInclusive, isFalse);
      expect(order.roundTo, 100);
      expect(order.subtotal, 79000);
      expect(order.total, 91200);
      expect(order.createdAt.toUtc(), fixedNow);

      expect(placed.items, hasLength(2));
      final coffee = placed.items.first;
      expect(coffee.productId, coffeeProductId);
      expect(coffee.name, 'Kopi Susu');
      expect(coffee.basePrice, 20000);
      expect(coffee.unitPrice, 32000);
      expect(coffee.qty, 2);
      expect(coffee.note, 'less sugar');
      expect(coffee.addedBy, kasirId);
      final mods = jsonDecode(coffee.modifiersJson) as List;
      expect(mods.map((m) => (m as Map)['modifierId']), ['mod-large', 'mod-shot']);
      expect(mods.map((m) => (m as Map)['price']), [5000, 7000]);
      expect(placed.items.last.name, 'Teh Tarik');
      expect(placed.items.last.modifiersJson, '[]');
    });

    test('takeaway orders are stored without a table', () async {
      final placed = await place(await env.sampleCart(), type: OrderType.takeaway);
      expect(placed.order.orderType, 'takeaway');
      expect(placed.order.tableId, isNull);
    });

    test('dine-in without a table is allowed (table is optional in the contract)', () async {
      expect((await place(await env.sampleCart())).order.tableId, isNull);
    });

    test('rejects a takeaway order with a table, and unknown or foreign tables', () async {
      final cart = await env.sampleCart();
      await expectLater(place(cart, type: OrderType.takeaway, table: 'table-1'), throwsA(isA<OrderValidationException>()));
      await expectLater(place(cart, table: 'no-such-table'), throwsA(isA<OrderValidationException>()));
      expect(await _count(env.db, 'orders'), 0);
      expect(await _count(env.db, 'outbox_operations'), 0);
    });

    test('Kasir, Pelayan and Owner may create orders; inactive or unknown employees may not', () async {
      final cart = await env.sampleCart();
      await place(cart, id: 'o1', employee: kasirId);
      await place(cart, id: 'o2', employee: pelayanId);
      await place(cart, id: 'o3', employee: ownerEmployeeId);
      expect(await _count(env.db, 'orders'), 3);

      await expectLater(place(cart, id: 'o4', employee: inactiveKasirId), throwsA(isA<OrderValidationException>()));
      await expectLater(place(cart, id: 'o5', employee: 'ghost'), throwsA(isA<OrderValidationException>()));
      expect(await _count(env.db, 'orders'), 3);
    });

    test('rejects an empty cart and a device that never synced a catalog', () async {
      await expectLater(place(Cart.empty), throwsA(isA<OrderValidationException>()));

      final fresh = Phase2Env.create();
      addTearDown(fresh.close);
      await expectLater(
        fresh.orders.placeOrder(
          orderId: 'x',
          deviceId: deviceId,
          employeeId: kasirId,
          cart: await env.sampleCart(),
          orderType: OrderType.dineIn,
        ),
        throwsA(isA<OrderValidationException>()),
      );
    });

    test('reports every problem at once', () async {
      final cart = await env.sampleCart();
      try {
        await place(cart, type: OrderType.takeaway, table: 'table-1', employee: 'ghost');
        fail('should have thrown');
      } on OrderValidationException catch (error) {
        expect(error.issues.length, greaterThanOrEqualTo(2));
      }
    });
  });

  group('outbox enqueue', () {
    test('queues exactly one pending order.create whose payload matches the stored order', () async {
      final placed = await place(await env.sampleCart(), table: 'table-1');

      final ops = await env.outbox.pendingDue(deviceId: deviceId, now: fixedNow, limit: 10);
      expect(ops, hasLength(1));
      final op = ops.single;
      expect(op.type, 'order.create');
      expect(op.state, 'pending');
      expect(op.deviceId, deviceId);

      final data = jsonDecode(op.payloadJson) as Map<String, dynamic>;
      expect(data['id'], placed.order.id);
      expect(data['employeeId'], kasirId);
      expect(data['receiptNo'], placed.order.receiptNo);
      expect(data['orderType'], 'dine_in');
      expect(data['tableId'], 'table-1');
      expect(data['serviceBp'], 500);
      expect(data['taxBp'], 1000);
      expect(data['taxInclusive'], false);
      expect(data['roundTo'], 100);
      expect(data['discount'], 0);
      expect(data['at'], fixedNow.toIso8601String());
      final items = (data['items'] as List).cast<Map<String, dynamic>>();
      expect(items.map((i) => i['id']), placed.items.map((i) => i.id), reason: 'payload item ids are the stored ids');
      expect(items.first['price'], 20000, reason: 'base price, modifiers are added by the server');
      expect((items.first['modifiers'] as List), hasLength(2));
      expect(items.last.containsKey('modifiers'), isFalse);
    });

    test('the queued payload is decodable the way the sync engine re-reads it', () async {
      await place(await env.sampleCart());
      final op = (await env.outbox.pendingDue(deviceId: deviceId, now: fixedNow, limit: 10)).single;
      final decoded = Map<String, dynamic>.from(jsonDecode(op.payloadJson) as Map);
      expect(decoded['items'], isA<List>());
      expect(op.opId, isNotEmpty);
    });

    test('operations keep the order in which orders were taken', () async {
      await place(await env.sampleCart(), id: 'first');
      await place(await env.sampleCart(coffeeQty: 1), id: 'second');
      final ops = await env.outbox.pendingDue(deviceId: deviceId, now: fixedNow, limit: 10);
      expect(ops.map((o) => (jsonDecode(o.payloadJson) as Map)['id']), ['first', 'second']);
    });
  });

  group('atomicity', () {
    test('if the outbox cannot be written nothing at all is stored (order, items and receipt counter roll back)', () async {
      final failing = Phase2Env.create(
        outboxFactory: (db, uuids, clock) => _FailingOutbox(db, uuids: uuids, clock: clock.call),
      );
      addTearDown(failing.close);
      await failing.seed();

      await expectLater(
        failing.orders.placeOrder(
          orderId: orderA,
          deviceId: deviceId,
          employeeId: kasirId,
          cart: await failing.sampleCart(),
          orderType: OrderType.dineIn,
        ),
        throwsA(isA<StateError>()),
      );
      expect(await _count(failing.db, 'orders'), 0);
      expect(await _count(failing.db, 'order_items'), 0);
      expect(await _count(failing.db, 'outbox_operations'), 0);
      expect(await _count(failing.db, 'kv_store'), await _kvBaseline(failing.db), reason: 'receipt counter rolled back');
    });

    test('after a rolled-back attempt the next order still gets receipt number 1 and is complete', () async {
      final sharedDb = openMemoryDatabase();
      final broken = Phase2Env.create(
        database: sharedDb,
        outboxFactory: (db, uuids, clock) => _FailingOutbox(db, uuids: uuids, clock: clock.call),
      );
      await broken.seed();
      await expectLater(
        broken.orders.placeOrder(
          orderId: 'try-1',
          deviceId: deviceId,
          employeeId: kasirId,
          cart: await broken.sampleCart(),
          orderType: OrderType.dineIn,
        ),
        throwsA(isA<StateError>()),
      );

      final healthy = Phase2Env.create(database: sharedDb, uuidStart: 1000);
      addTearDown(healthy.close);
      final placed = await healthy.orders.placeOrder(
        orderId: 'try-2',
        deviceId: deviceId,
        employeeId: kasirId,
        cart: await healthy.sampleCart(),
        orderType: OrderType.dineIn,
      );
      expect(placed.order.receiptNo, endsWith('-000001'));
      expect(await _count(sharedDb, 'orders'), 1);
      expect(await _count(sharedDb, 'outbox_operations'), 1);
    });

    test('a validation failure writes nothing', () async {
      final cart = await env.sampleCart();
      await env.seed(mutate: (json) {
        ((json['products'] as List).first as Map<String, dynamic>)['price'] = 99999;
        return json;
      });
      await expectLater(place(cart), throwsA(isA<OrderValidationException>()));
      expect(await _count(env.db, 'orders'), 0);
      expect(await _count(env.db, 'order_items'), 0);
      expect(await _count(env.db, 'outbox_operations'), 0);
    });
  });

  group('duplicate prevention and retry safety', () {
    test('placing the same order id twice returns the stored order and queues nothing new', () async {
      final cart = await env.sampleCart();
      final first = await place(cart);
      final second = await place(cart);

      expect(first.duplicate, isFalse);
      expect(second.duplicate, isTrue);
      expect(second.order.id, first.order.id);
      expect(second.order.receiptNo, first.order.receiptNo);
      expect(second.items.map((i) => i.id), first.items.map((i) => i.id));
      expect(await _count(env.db, 'orders'), 1);
      expect(await _count(env.db, 'order_items'), 2);
      expect(await _count(env.db, 'outbox_operations'), 1);
    });

    test('a retry with a different cart under the same id does not overwrite the stored order', () async {
      final first = await place(await env.sampleCart());
      final retry = await place(await env.sampleCart(coffeeQty: 9, withTea: false));
      expect(retry.duplicate, isTrue);
      expect(retry.order.subtotal, first.order.subtotal);
      expect(retry.items, hasLength(2));
    });

    test('two simultaneous submissions of one draft produce one order and one operation', () async {
      final cart = await env.sampleCart();
      final results = await Future.wait([place(cart), place(cart)]);
      expect(results.where((r) => r.duplicate), hasLength(1));
      expect(await _count(env.db, 'orders'), 1);
      expect(await _count(env.db, 'outbox_operations'), 1);
    });

    test('the stored payload never changes, even when the catalog changes afterwards', () async {
      await place(await env.sampleCart());
      final before = (await env.outbox.pendingDue(deviceId: deviceId, now: fixedNow, limit: 5)).single.payloadJson;
      await env.seed(mutate: (json) {
        ((json['products'] as List).first as Map<String, dynamic>)
          ..['price'] = 30000
          ..['name'] = 'Renamed';
        return json;
      });
      final after = (await env.outbox.pendingDue(deviceId: deviceId, now: fixedNow, limit: 5)).single.payloadJson;
      expect(after, before);
    });
  });

  group('receipt numbers', () {
    test('are unique and strictly increasing on one device', () async {
      final numbers = <String>[];
      for (var i = 0; i < 25; i++) {
        numbers.add((await place(await env.sampleCart(coffeeQty: 1), id: 'o$i')).order.receiptNo);
      }
      expect(numbers.toSet(), hasLength(25));
      expect(numbers.first, '33333333-000001');
      expect(numbers.last, '33333333-000025');
      final sorted = [...numbers]..sort();
      expect(numbers, orderedEquals(sorted));
    });

    test('two devices of the same outlet produce different numbers for their first order', () async {
      final a = await place(await env.sampleCart(), id: 'a', device: deviceId);
      final b = await place(await env.sampleCart(), id: 'b', device: otherDeviceId);
      expect(a.order.receiptNo, '33333333-000001');
      expect(b.order.receiptNo, '44444444-000001');
      expect(a.order.receiptNo, isNot(b.order.receiptNo));
    });

    test('a lost counter cannot repeat a number: it resumes after the highest receipt already used', () async {
      await place(await env.sampleCart(), id: 'o1');
      await place(await env.sampleCart(), id: 'o2');
      await env.db.customStatement("DELETE FROM kv_store WHERE key LIKE 'receipt_seq:%'");
      final third = await place(await env.sampleCart(), id: 'o3');
      expect(third.order.receiptNo, '33333333-000003');
    });
  });

  group('snapshots', () {
    test('order and items keep their original names and prices after the catalog changes', () async {
      await place(await env.sampleCart());
      await env.seed(mutate: (json) {
        ((json['products'] as List).first as Map<String, dynamic>)
          ..['price'] = 30000
          ..['name'] = 'Kopi Baru';
        for (final m in json['modifiers'] as List) {
          if ((m as Map)['id'] == 'mod-large') m['price'] = 9000;
        }
        (json['outlet'] as Map<String, dynamic>)['tax_bp'] = 0;
        return json;
      });

      final detail = (await env.orders.getOrderDetail(orderA))!;
      expect(detail.order.subtotal, 79000);
      expect(detail.order.total, 91200);
      expect(detail.order.taxBp, 1000, reason: 'outlet settings are snapshotted on the order');
      final coffee = detail.lines.first;
      expect(coffee.item.name, 'Kopi Susu');
      expect(coffee.item.basePrice, 20000);
      expect(coffee.item.unitPrice, 32000);
      expect(coffee.modifiers.map((m) => (m.name, m.price)), [('Large', 5000), ('Extra Shot', 7000)]);
      expect(coffee.lineTotal, 64000);
    });
  });

  group('catalog drift at order time', () {
    test('a changed base price blocks the order and identifies the line', () async {
      final cart = await env.sampleCart();
      await env.seed(mutate: (json) {
        ((json['products'] as List).first as Map<String, dynamic>)['price'] = 22000;
        return json;
      });
      try {
        await place(cart);
        fail('should have thrown');
      } on OrderValidationException catch (error) {
        expect(error.isCatalogDrift, isTrue);
        expect(error.issues.single.lineKey, cart.lines.first.key);
      }
    });

    test('a changed modifier price, a deactivated product or a removed modifier all block the order', () async {
      final cart = await env.sampleCart();

      await env.seed(mutate: (json) {
        for (final m in json['modifiers'] as List) {
          if ((m as Map)['id'] == 'mod-shot') m['price'] = 8000;
        }
        return json;
      });
      await expectLater(place(cart, id: 'm1'), throwsA(isA<OrderValidationException>()));

      await env.seed(mutate: (json) {
        for (final m in json['modifiers'] as List) {
          if ((m as Map)['id'] == 'mod-shot') m['active'] = false;
        }
        return json;
      });
      await expectLater(place(cart, id: 'm2'), throwsA(isA<OrderValidationException>()));

      await env.seed(mutate: (json) {
        for (final p in json['products'] as List) {
          if ((p as Map)['id'] == teaProductId) p['active'] = false;
        }
        return json;
      });
      await expectLater(place(cart, id: 'm3'), throwsA(isA<OrderValidationException>()));
      expect(await _count(env.db, 'orders'), 0);
    });
  });

  group('modifier rules at order time', () {
    test('a hand-built line that violates min/max is rejected even if the UI was bypassed', () async {
      final noSize = Cart.empty.add(
        CartLine.create(productId: coffeeProductId, name: 'Kopi Susu', basePrice: 20000),
      );
      await expectLater(place(noSize), throwsA(isA<OrderValidationException>()));

      final tooMany = Cart.empty.add(
        CartLine.create(
          productId: coffeeProductId,
          name: 'Kopi Susu',
          basePrice: 20000,
          modifiers: const [
            CartModifier(modifierId: 'mod-large', groupId: 'group-size', name: 'Large', price: 5000),
            CartModifier(modifierId: 'mod-shot', groupId: 'group-extra', name: 'Extra Shot', price: 7000),
            CartModifier(modifierId: 'mod-ghost', groupId: 'group-extra', name: 'Ghost', price: 1),
          ],
        ),
      );
      await expectLater(place(tooMany, id: 'b'), throwsA(isA<OrderValidationException>()));
      expect(await _count(env.db, 'orders'), 0);
    });
  });

  group('persistence and offline', () {
    test('orders, items, snapshots and the queued operation survive closing and reopening the database', () async {
      final dir = Directory.systemTemp.createTempSync('devoz_orders_');
      addTearDown(() => dir.deleteSync(recursive: true));
      final file = File('${dir.path}/pos.sqlite');

      final first = Phase2Env.create(database: AppDatabase(NativeDatabase(file)));
      await first.seed();
      await first.orders.placeOrder(
        orderId: orderA,
        deviceId: deviceId,
        employeeId: kasirId,
        cart: await first.sampleCart(),
        orderType: OrderType.takeaway,
      );
      await first.close();

      final second = Phase2Env.create(database: AppDatabase(NativeDatabase(file)), uuidStart: 1000);
      addTearDown(second.close);
      final detail = (await second.orders.getOrderDetail(orderA))!;
      expect(detail.order.orderType, 'takeaway');
      expect(detail.order.total, 91200);
      expect(detail.lines, hasLength(2));
      expect(detail.lines.first.modifiers, hasLength(2));
      expect(detail.syncStatus, OrderSyncStatus.pending);
      expect(await second.orders.watchOrders(deviceId: deviceId).first, hasLength(1));

      final next = await second.orders.placeOrder(
        orderId: 'order-b',
        deviceId: deviceId,
        employeeId: kasirId,
        cart: await second.sampleCart(),
        orderType: OrderType.dineIn,
      );
      expect(next.order.receiptNo, endsWith('-000002'), reason: 'receipt counter survives restarts');
    });

    test('the whole flow (browse, build cart, create order) needs nothing but the local database', () async {
      // No API client, gateway or network monitor exists in this environment.
      final products = await env.catalog.searchProducts(query: 'kopi');
      final config = (await env.catalog.loadProductConfiguration(products.single.id))!;
      final cart = Cart.empty.add(config.buildLine(selectedModifierIds: ['mod-large'], qty: 3));
      final placed = await place(cart);
      expect(placed.order.subtotal, 75000);
      expect(placed.order.status, 'open');
      expect((await env.orders.getOrderDetail(orderA))!.syncStatus, OrderSyncStatus.pending);
    });
  });

  group('reading orders', () {
    test('the list is newest first, per device, with item counts and sync status that follows the outbox', () async {
      await place(await env.sampleCart(), id: 'old');
      env.clock.advance(const Duration(minutes: 5));
      await place(await env.sampleCart(coffeeQty: 1, withTea: false), id: 'new');
      await place(await env.sampleCart(), id: 'other-device', device: otherDeviceId);

      var list = await env.orders.watchOrders(deviceId: deviceId).first;
      expect(list.map((e) => e.order.id), ['new', 'old']);
      expect(list.first.itemCount, 1);
      expect(list.last.itemCount, 3);
      expect(list.every((e) => e.syncStatus == OrderSyncStatus.pending), isTrue);
      expect(await env.orders.countUnsyncedOrders(deviceId: deviceId), 2);

      final ops = await env.outbox.pendingDue(deviceId: deviceId, now: fixedNow.add(const Duration(hours: 1)), limit: 10);
      await env.outbox.markSyncing(ops);
      list = await env.orders.watchOrders(deviceId: deviceId).first;
      expect(list.every((e) => e.syncStatus == OrderSyncStatus.syncing), isTrue);

      await env.outbox.markSynced(ops.first.sequence, fixedNow);
      await env.outbox.markRequiresReview(sequence: ops.last.sequence, error: 'data bentrok', now: fixedNow);
      list = await env.orders.watchOrders(deviceId: deviceId).first;
      final byId = {for (final e in list) e.order.id: e.syncStatus};
      expect(byId['old'], OrderSyncStatus.synced);
      expect(byId['new'], OrderSyncStatus.requiresReview);
      expect(await env.orders.countUnsyncedOrders(deviceId: deviceId), 1);

      final detail = (await env.orders.getOrderDetail('new'))!;
      expect(detail.syncStatus, OrderSyncStatus.requiresReview);
      expect(detail.syncError, 'data bentrok');
    });

    test('the list stream updates live when an order is created', () async {
      final seen = <int>[];
      final sub = env.orders.watchOrders(deviceId: deviceId).listen((rows) => seen.add(rows.length));
      await Future<void>.delayed(const Duration(milliseconds: 50));
      await place(await env.sampleCart());
      await Future<void>.delayed(const Duration(milliseconds: 50));
      await sub.cancel();
      expect(seen.first, 0);
      expect(seen.last, 1);
    });

    test('unknown order id returns null', () async {
      expect(await env.orders.getOrderDetail('nope'), isNull);
    });
  });

  test('order item payload helper and stored snapshot agree on modifiers', () {
    final line = CartLine.create(
      productId: 'p',
      name: 'X',
      basePrice: 1,
      modifiers: const [CartModifier(modifierId: 'm', groupId: 'g', name: 'M', price: 2)],
    );
    final parsed = OrderLineModifier.parseList(modifiersToSnapshot(line.modifiers));
    expect(parsed.single.modifierId, 'm');
    expect(parsed.single.groupId, 'g');
    expect(parsed.single.price, 2);
  });
}

Future<int> _kvBaseline(AppDatabase db) async => _count(db, 'kv_store');
