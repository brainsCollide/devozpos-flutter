import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';

import 'package:devoz_pos/core/sync/canonical_json.dart';
import 'package:devoz_pos/features/cart/domain/cart.dart';
import 'package:devoz_pos/features/orders/domain/order_models.dart';
import 'package:devoz_pos/features/orders/domain/order_payload.dart';
import 'package:devoz_pos/features/orders/domain/receipt_number.dart';

void main() {
  group('ReceiptNumber', () {
    const device = '3f9a12c4-1111-4222-8333-444455556666';

    test('uses the first 8 hex characters of the device id and a padded counter', () {
      expect(ReceiptNumber.devicePrefix(device), '3F9A12C4');
      expect(ReceiptNumber.format(deviceId: device, sequence: 17), '3F9A12C4-000017');
      expect(ReceiptNumber.format(deviceId: device, sequence: 1234567), '3F9A12C4-1234567');
      expect(ReceiptNumber.shortLabel('3F9A12C4-000017'), '#000017');
    });

    test('different devices produce different numbers for the same counter', () {
      const other = '3f9a12c5-1111-4222-8333-444455556666';
      expect(
        ReceiptNumber.format(deviceId: device, sequence: 1),
        isNot(ReceiptNumber.format(deviceId: other, sequence: 1)),
      );
    });

    test('rejects invalid input', () {
      expect(() => ReceiptNumber.format(deviceId: device, sequence: 0), throwsArgumentError);
      expect(() => ReceiptNumber.devicePrefix('abc'), throwsArgumentError);
    });
  });

  group('order.create payload', () {
    final at = DateTime.utc(2026, 12, 30, 8, 15);
    final line = CartLine.create(
      productId: 'p1',
      name: 'Kopi Susu',
      basePrice: 20000,
      qty: 2,
      note: 'less sugar',
      modifiers: const [CartModifier(modifierId: 'm1', groupId: 'g1', name: 'Large', price: 5000)],
    );
    final plain = CartLine.create(productId: 'p2', name: 'Teh', basePrice: 15000);

    Map<String, dynamic> build({String? tableId, OrderType type = OrderType.dineIn}) => buildOrderCreatePayload(
          orderId: 'order-1',
          employeeId: 'emp-1',
          receiptNo: '3F9A12C4-000001',
          orderType: type,
          tableId: tableId,
          serviceBp: 500,
          taxBp: 1000,
          taxInclusive: false,
          roundTo: 100,
          at: at,
          items: [
            OrderItemDraft(itemId: 'item-1', line: line),
            OrderItemDraft(itemId: 'item-2', line: plain),
          ],
        );

    test('has the documented shape (API_INTEGRATION.md §5)', () {
      final data = build(tableId: 'table-1');
      expect(data['id'], 'order-1');
      expect(data['employeeId'], 'emp-1');
      expect(data['receiptNo'], '3F9A12C4-000001');
      expect(data['orderType'], 'dine_in');
      expect(data['tableId'], 'table-1');
      expect(data['serviceBp'], 500);
      expect(data['taxBp'], 1000);
      expect(data['taxInclusive'], false);
      expect(data['roundTo'], 100);
      expect(data['discount'], 0);
      expect(data['at'], '2026-12-30T08:15:00.000Z');

      final items = (data['items'] as List).cast<Map<String, dynamic>>();
      expect(items, hasLength(2));
      expect(items[0], {
        'id': 'item-1',
        'productId': 'p1',
        'name': 'Kopi Susu',
        'price': 20000,
        'qty': 2,
        'note': 'less sugar',
        'modifiers': [
          {'modifierId': 'm1', 'name': 'Large', 'price': 5000},
        ],
      });
      expect(items[1], {'id': 'item-2', 'productId': 'p2', 'name': 'Teh', 'price': 15000, 'qty': 1});
    });

    test('item price is the base price, never base plus modifiers', () {
      final items = (build()['items'] as List).cast<Map<String, dynamic>>();
      expect(items.first['price'], 20000);
      expect(line.unitPrice, 25000);
    });

    test('optional keys are omitted and takeaway has no tableId', () {
      final data = build(type: OrderType.takeaway);
      expect(data['orderType'], 'takeaway');
      expect(data.containsKey('tableId'), isFalse);
      expect(data.containsKey('discountApprovedBy'), isFalse);
    });

    test('survives a JSON round trip unchanged (what the outbox stores and the engine re-sends)', () {
      final data = build(tableId: 'table-1');
      final roundTripped = jsonDecode(jsonEncode(data));
      expect(canonicalJson(roundTripped), canonicalJson(data));
    });
  });

  group('OrderSyncStatus', () {
    test('maps outbox states', () {
      expect(OrderSyncStatus.fromOutboxState(null), OrderSyncStatus.notQueued);
      expect(OrderSyncStatus.fromOutboxState('pending'), OrderSyncStatus.pending);
      expect(OrderSyncStatus.fromOutboxState('syncing'), OrderSyncStatus.syncing);
      expect(OrderSyncStatus.fromOutboxState('synced'), OrderSyncStatus.synced);
      expect(OrderSyncStatus.fromOutboxState('failed').needsAttention, isTrue);
      expect(OrderSyncStatus.fromOutboxState('requires_review').needsAttention, isTrue);
      expect(OrderSyncStatus.fromOutboxState('synced').isAcknowledged, isTrue);
    });
  });
}
