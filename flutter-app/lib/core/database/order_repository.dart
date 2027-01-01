import 'dart:convert';

import 'package:drift/drift.dart';

import 'package:devoz_pos/core/auth/employee_role.dart';
import 'package:devoz_pos/core/database/app_database.dart';
import 'package:devoz_pos/core/database/catalog_repository.dart';
import 'package:devoz_pos/core/database/outbox_repository.dart';
import 'package:devoz_pos/core/sync/outbox_state.dart';
import 'package:devoz_pos/core/utils/clock.dart';
import 'package:devoz_pos/core/utils/uuid_generator.dart';
import 'package:devoz_pos/features/cart/domain/cart.dart';
import 'package:devoz_pos/features/cart/domain/order_totals.dart';
import 'package:devoz_pos/features/orders/domain/order_models.dart';
import 'package:devoz_pos/features/orders/domain/order_payload.dart';
import 'package:devoz_pos/features/orders/domain/receipt_number.dart';

/// Result of [OrderRepository.placeOrder].
class PlacedOrder {
  const PlacedOrder({required this.order, required this.items, required this.duplicate});

  final LocalOrder order;
  final List<LocalOrderItem> items;

  /// True when an order with the same id already existed: nothing was written
  /// and no second outbox operation was created (idempotent retry).
  final bool duplicate;
}

/// Entry of the local order list.
class OrderListEntry {
  const OrderListEntry({required this.order, required this.itemCount, required this.syncStatus});

  final LocalOrder order;
  final int itemCount;
  final OrderSyncStatus syncStatus;
}

class OrderLineView {
  const OrderLineView({required this.item, required this.modifiers});

  final LocalOrderItem item;
  final List<OrderLineModifier> modifiers;

  int get lineTotal => item.unitPrice * item.qty;
}

class OrderDetail {
  const OrderDetail({required this.order, required this.lines, required this.syncStatus, this.syncError});

  final LocalOrder order;
  final List<OrderLineView> lines;
  final OrderSyncStatus syncStatus;

  /// Last server/backoff message of the `order.create` operation, if any.
  final String? syncError;
}

/// Creates and reads local orders.
///
/// **Atomicity.** [placeOrder] writes the `orders` row, every `order_items`
/// row, the receipt counter and the `order.create` outbox operation in **one
/// SQLite transaction**. Either all of it exists or none of it does; there is
/// no state in which an order exists without a queued operation or the other
/// way round.
///
/// **Idempotency.** The caller supplies the order id (a UUID generated once
/// per checkout draft). Calling [placeOrder] again with the same id returns the
/// stored order and does not enqueue a second operation, so a double tap or a
/// retry after an interrupted UI cannot create two orders.
class OrderRepository {
  OrderRepository(
    this._db, {
    required CatalogRepository catalog,
    required OutboxRepository outbox,
    required this.uuids,
    required this.clock,
  })  : _catalog = catalog,
        _outbox = outbox;

  static const String _receiptSequencePrefix = 'receipt_seq:';

  final AppDatabase _db;
  final CatalogRepository _catalog;
  final OutboxRepository _outbox;
  final UuidGenerator uuids;
  final Clock clock;

  Future<PlacedOrder> placeOrder({
    required String orderId,
    required String deviceId,
    required String employeeId,
    required Cart cart,
    required OrderType orderType,
    String? tableId,
  }) {
    return _db.transaction(() async {
      final existing = await (_db.select(_db.orders)..where((t) => t.id.equals(orderId))).getSingleOrNull();
      if (existing != null) {
        return PlacedOrder(order: existing, items: await _itemsOf(orderId), duplicate: true);
      }

      final issues = <OrderIssue>[];
      if (cart.isEmpty) issues.add(const OrderIssue('Keranjang kosong.'));

      final employee = await _catalog.findEmployee(employeeId);
      final role = employee == null ? null : EmployeeRole.tryParse(employee.role);
      if (employee == null || !employee.active) {
        issues.add(const OrderIssue('Karyawan tidak aktif atau tidak ditemukan. Pilih kasir lagi.'));
      } else if (role == null || !role.canTakeOrders) {
        issues.add(const OrderIssue('Peran karyawan ini tidak boleh membuat order.'));
      }

      final outlet = await _catalog.getOutlet();
      if (outlet == null) {
        issues.add(const OrderIssue('Katalog belum disinkronkan. Sinkronkan sekali saat online.'));
      }

      String? resolvedTableId;
      if (orderType == OrderType.takeaway) {
        if (tableId != null) issues.add(const OrderIssue('Order bawa pulang tidak boleh memakai meja.'));
      } else if (tableId != null) {
        final table = await _catalog.findTable(tableId);
        if (table == null || !table.active) {
          issues.add(const OrderIssue('Meja tidak ditemukan atau tidak aktif.'));
        } else if (outlet != null && table.outletId != outlet.id) {
          issues.add(const OrderIssue('Meja bukan milik outlet perangkat ini.'));
        } else {
          resolvedTableId = table.id;
        }
      }

      issues.addAll(await _validateLines(cart));
      if (issues.isNotEmpty) throw OrderValidationException(issues);

      final now = clock();
      final cachedOutlet = outlet!;
      final totals = OrderTotals.compute(
        subtotal: cart.subtotal,
        serviceBp: cachedOutlet.serviceBp,
        taxBp: cachedOutlet.taxBp,
        taxInclusive: cachedOutlet.taxInclusive,
        roundTo: cachedOutlet.roundTo,
      );
      final sequence = await _nextReceiptSequence(deviceId, now);
      final receiptNo = ReceiptNumber.format(deviceId: deviceId, sequence: sequence);
      final drafts = [for (final line in cart.lines) OrderItemDraft(itemId: uuids.v4(), line: line)];

      await _db.into(_db.orders).insert(
            OrdersCompanion.insert(
              id: orderId,
              outletId: cachedOutlet.id,
              deviceId: deviceId,
              tableId: Value(resolvedTableId),
              employeeId: employeeId,
              receiptNo: receiptNo,
              orderType: orderType.apiValue,
              serviceBp: cachedOutlet.serviceBp,
              taxBp: cachedOutlet.taxBp,
              taxInclusive: cachedOutlet.taxInclusive,
              roundTo: cachedOutlet.roundTo,
              subtotal: Value(totals.subtotal),
              total: Value(totals.total),
              status: const Value('open'),
              createdAt: now,
              updatedAt: now,
            ),
          );

      for (final draft in drafts) {
        final line = draft.line;
        await _db.into(_db.orderItems).insert(
              OrderItemsCompanion.insert(
                id: draft.itemId,
                orderId: orderId,
                productId: line.productId,
                name: line.name,
                basePrice: line.basePrice,
                unitPrice: line.unitPrice,
                qty: line.qty,
                note: Value(line.note),
                modifiersJson: Value(jsonEncode(modifiersToSnapshot(line.modifiers))),
                addedBy: employeeId,
              ),
            );
      }

      await _outbox.enqueue(
        deviceId: deviceId,
        type: 'order.create',
        data: buildOrderCreatePayload(
          orderId: orderId,
          employeeId: employeeId,
          receiptNo: receiptNo,
          orderType: orderType,
          tableId: resolvedTableId,
          serviceBp: cachedOutlet.serviceBp,
          taxBp: cachedOutlet.taxBp,
          taxInclusive: cachedOutlet.taxInclusive,
          roundTo: cachedOutlet.roundTo,
          at: now,
          items: drafts,
        ),
      );

      final stored = await (_db.select(_db.orders)..where((t) => t.id.equals(orderId))).getSingle();
      return PlacedOrder(order: stored, items: await _itemsOf(orderId), duplicate: false);
    });
  }

  /// Re-checks every cart line against the cached catalog **inside** the
  /// order transaction, so the order is built from the same data it was
  /// validated against.
  Future<List<OrderIssue>> _validateLines(Cart cart) async {
    final issues = <OrderIssue>[];
    for (final line in cart.lines) {
      final config = await _catalog.loadProductConfiguration(line.productId);
      if (config == null) {
        issues.add(OrderIssue('${line.name}: produk tidak ada lagi di katalog.', lineKey: line.key));
        continue;
      }
      final blocked = config.unavailableReason;
      if (blocked != null) {
        issues.add(OrderIssue('${line.name}: $blocked', lineKey: line.key));
        continue;
      }
      if (config.basePrice != line.basePrice) {
        issues.add(OrderIssue('${line.name}: harga berubah di katalog. Perbarui keranjang.', lineKey: line.key));
      }
      for (final modifier in line.modifiers) {
        final option = config.optionById(modifier.modifierId);
        if (option != null && option.price != modifier.price) {
          issues.add(
            OrderIssue('${line.name}: harga "${option.name}" berubah di katalog. Perbarui keranjang.', lineKey: line.key),
          );
        }
      }
      for (final issue in config.validateSelection(line.modifiers.map((m) => m.modifierId))) {
        issues.add(OrderIssue('${line.name}: ${issue.message}', lineKey: line.key));
      }
      if (line.qty < 1 || line.qty > maxLineQuantity) {
        issues.add(OrderIssue('${line.name}: jumlah tidak valid.', lineKey: line.key));
      }
      if (line.note.length > maxNoteLength) {
        issues.add(OrderIssue('${line.name}: catatan terlalu panjang.', lineKey: line.key));
      }
    }
    return issues;
  }

  /// Reads, increments and stores the per-device receipt counter. Must run
  /// inside the order transaction. It never trusts the stored counter alone:
  /// it also looks at the highest receipt already used by this device, so a
  /// lost or reset counter cannot produce a repeated number.
  Future<int> _nextReceiptSequence(String deviceId, DateTime now) async {
    final key = '$_receiptSequencePrefix$deviceId';
    final stored = await (_db.select(_db.kvRows)..where((t) => t.key.equals(key))).getSingleOrNull();
    final counter = int.tryParse(stored?.value ?? '') ?? 0;

    final prefix = ReceiptNumber.devicePrefix(deviceId);
    final latest = await _db
        .customSelect(
          'SELECT receipt_no FROM orders WHERE device_id = ? AND receipt_no LIKE ? '
          'ORDER BY length(receipt_no) DESC, receipt_no DESC LIMIT 1',
          variables: [Variable<String>(deviceId), Variable<String>('$prefix-%')],
        )
        .getSingleOrNull();
    var highest = 0;
    if (latest != null) {
      final receipt = latest.read<String>('receipt_no');
      highest = int.tryParse(receipt.substring(receipt.lastIndexOf('-') + 1)) ?? 0;
    }

    final next = (counter > highest ? counter : highest) + 1;
    await _db.into(_db.kvRows).insertOnConflictUpdate(
          KvRowsCompanion.insert(key: key, value: '$next', updatedAt: now),
        );
    return next;
  }

  Future<List<LocalOrderItem>> _itemsOf(String orderId) {
    return (_db.select(_db.orderItems)
          ..where((t) => t.orderId.equals(orderId))
          ..orderBy([(t) => OrderingTerm.asc(t.rowId)]))
        .get();
  }

  static const String _listSql = '''
    SELECT o.*,
      (SELECT COALESCE(SUM(qty), 0) FROM order_items i WHERE i.order_id = o.id AND i.voided_at IS NULL) AS item_count,
      (SELECT x.state FROM outbox_operations x
         WHERE x.type = 'order.create' AND json_extract(x.payload_json, '\$.id') = o.id
         ORDER BY x.sequence DESC LIMIT 1) AS sync_state
    FROM orders o
    WHERE o.device_id = ?
    ORDER BY o.created_at DESC, o.id DESC
    LIMIT ?
  ''';

  /// Newest first. Streams re-emit when orders or the outbox change, so the
  /// sync badge moves from "Menunggu" to "Tersinkron" without a refresh.
  Stream<List<OrderListEntry>> watchOrders({required String deviceId, int limit = 200}) {
    return _db
        .customSelect(
          _listSql,
          variables: [Variable<String>(deviceId), Variable<int>(limit)],
          readsFrom: {_db.orders, _db.orderItems, _db.outboxRows},
        )
        .watch()
        .map(
          (rows) => [
            for (final row in rows)
              OrderListEntry(
                order: _db.orders.map(row.data),
                itemCount: row.read<int>('item_count'),
                syncStatus: OrderSyncStatus.fromOutboxState(row.readNullable<String>('sync_state')),
              ),
          ],
        );
  }

  Future<OrderDetail?> getOrderDetail(String orderId) async {
    final order = await (_db.select(_db.orders)..where((t) => t.id.equals(orderId))).getSingleOrNull();
    if (order == null) return null;
    final items = await _itemsOf(orderId);

    final op = await _db
        .customSelect(
          "SELECT state, last_error FROM outbox_operations WHERE type = 'order.create' "
          "AND json_extract(payload_json, '\$.id') = ? ORDER BY sequence DESC LIMIT 1",
          variables: [Variable<String>(orderId)],
        )
        .getSingleOrNull();

    return OrderDetail(
      order: order,
      lines: [for (final item in items) OrderLineView(item: item, modifiers: _decodeModifiers(item.modifiersJson))],
      syncStatus: OrderSyncStatus.fromOutboxState(op?.readNullable<String>('state')),
      syncError: op?.readNullable<String>('last_error'),
    );
  }

  Stream<OrderDetail?> watchOrderDetail(String orderId) {
    return _db
        .customSelect(
          'SELECT 1 AS x',
          readsFrom: {_db.orders, _db.orderItems, _db.outboxRows},
        )
        .watch()
        .asyncMap((_) => getOrderDetail(orderId));
  }

  List<OrderLineModifier> _decodeModifiers(String json) {
    try {
      return OrderLineModifier.parseList(jsonDecode(json));
    } on FormatException {
      return const [];
    }
  }

  /// Number of local orders whose `order.create` is not yet acknowledged.
  Future<int> countUnsyncedOrders({required String deviceId}) async {
    final row = await _db
        .customSelect(
          "SELECT COUNT(*) AS c FROM outbox_operations WHERE device_id = ? AND type = 'order.create' "
          'AND state != ?',
          variables: [Variable<String>(deviceId), Variable<String>(OutboxState.synced.dbValue)],
        )
        .getSingle();
    return row.read<int>('c');
  }
}
