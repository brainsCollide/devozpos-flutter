import 'package:devoz_pos/features/cart/domain/cart.dart';
import 'package:devoz_pos/features/orders/domain/order_models.dart';

/// One order line with its device-generated id (`items[].id` becomes the
/// server's order item id and is needed later for `item.void`).
class OrderItemDraft {
  const OrderItemDraft({required this.itemId, required this.line});

  final String itemId;
  final CartLine line;
}

/// Builds the `data` of an `order.create` operation exactly as documented in
/// API_INTEGRATION.md §5 / §10.
///
/// - `items[].price` is the **base** price (server adds master modifier prices).
/// - `modifiers[].price` is included because the server verifies it against
///   master data (`harga modifier … tidak sesuai master`).
/// - Optional keys (`tableId`, empty `note`, empty `modifiers`) are omitted,
///   matching the verified examples; `discount` is always 0 in Phase 2
///   (discounts need an owner approval flow that is out of scope).
/// - The payload is written to the outbox once and never rebuilt: the server
///   stores a hash of it and rejects the same op id with a different payload.
Map<String, dynamic> buildOrderCreatePayload({
  required String orderId,
  required String employeeId,
  required String receiptNo,
  required OrderType orderType,
  String? tableId,
  required int serviceBp,
  required int taxBp,
  required bool taxInclusive,
  required int roundTo,
  required DateTime at,
  required List<OrderItemDraft> items,
}) {
  return {
    'id': orderId,
    'employeeId': employeeId,
    'receiptNo': receiptNo,
    'orderType': orderType.apiValue,
    if (tableId != null) 'tableId': tableId,
    'serviceBp': serviceBp,
    'taxBp': taxBp,
    'taxInclusive': taxInclusive,
    'roundTo': roundTo,
    'discount': 0,
    'at': at.toUtc().toIso8601String(),
    'items': [
      for (final item in items)
        {
          'id': item.itemId,
          'productId': item.line.productId,
          'name': item.line.name,
          'price': item.line.basePrice,
          'qty': item.line.qty,
          if (item.line.note.isNotEmpty) 'note': item.line.note,
          if (item.line.modifiers.isNotEmpty)
            'modifiers': [
              for (final modifier in item.line.modifiers)
                {
                  'modifierId': modifier.modifierId,
                  'name': modifier.name,
                  'price': modifier.price,
                },
            ],
        },
    ],
  };
}

/// Item modifiers as stored in `order_items.modifiers_json` (snapshot).
List<Map<String, dynamic>> modifiersToSnapshot(
  Iterable<CartModifier> modifiers,
) => [
  for (final modifier in modifiers)
    {
      'modifierId': modifier.modifierId,
      'groupId': modifier.groupId,
      'name': modifier.name,
      'price': modifier.price,
    },
];

class OrderLineModifier {
  const OrderLineModifier({
    required this.modifierId,
    required this.name,
    required this.price,
    this.groupId,
  });

  final String modifierId;
  final String? groupId;
  final String name;
  final int price;

  static List<OrderLineModifier> parseList(Object? decoded) {
    if (decoded is! List) return const [];
    final result = <OrderLineModifier>[];
    for (final entry in decoded) {
      if (entry is! Map) continue;
      final id = entry['modifierId'];
      final name = entry['name'];
      final price = entry['price'];
      if (id is! String || name is! String || price is! num) continue;
      final group = entry['groupId'];
      result.add(
        OrderLineModifier(
          modifierId: id,
          groupId: group is String ? group : null,
          name: name,
          price: price.toInt(),
        ),
      );
    }
    return List.unmodifiable(result);
  }
}
