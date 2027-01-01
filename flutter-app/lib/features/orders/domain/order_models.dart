import 'package:devoz_pos/core/errors/app_exception.dart';

/// Order types accepted by `order.create` (API_INTEGRATION.md §5).
enum OrderType {
  dineIn('dine_in', 'Makan di tempat'),
  takeaway('takeaway', 'Bawa pulang');

  const OrderType(this.apiValue, this.label);

  final String apiValue;
  final String label;

  static OrderType? tryParse(String value) {
    for (final type in OrderType.values) {
      if (type.apiValue == value) return type;
    }
    return null;
  }
}

/// Sync state of one local order, derived from its `order.create` outbox
/// operation. The `orders` table itself carries no sync column on purpose:
/// the outbox is the single source of truth for "was this accepted by the
/// server", so the two can never disagree.
enum OrderSyncStatus {
  /// No outbox operation found (should not happen for orders made by Phase 2).
  notQueued('Tidak diantrekan'),
  pending('Menunggu sinkron'),
  syncing('Sedang dikirim'),
  synced('Tersinkron'),
  failed('Gagal kirim'),
  requiresReview('Perlu ditinjau');

  const OrderSyncStatus(this.label);

  final String label;

  static OrderSyncStatus fromOutboxState(String? state) => switch (state) {
        null => OrderSyncStatus.notQueued,
        'pending' => OrderSyncStatus.pending,
        'syncing' => OrderSyncStatus.syncing,
        'synced' => OrderSyncStatus.synced,
        'failed' => OrderSyncStatus.failed,
        'requires_review' => OrderSyncStatus.requiresReview,
        _ => OrderSyncStatus.pending,
      };

  bool get isAcknowledged => this == OrderSyncStatus.synced;
  bool get needsAttention => this == OrderSyncStatus.failed || this == OrderSyncStatus.requiresReview;
}

class OrderIssue {
  const OrderIssue(this.message, {this.lineKey});

  final String message;

  /// Cart line the issue belongs to, when it is about one line.
  final String? lineKey;

  @override
  String toString() => message;
}

/// Thrown by `OrderRepository.placeOrder` when the cart cannot become an order.
/// Nothing is written when this is thrown.
class OrderValidationException extends ValidationException {
  OrderValidationException(this.issues) : super(issues.map((issue) => issue.message).join('\n'));

  final List<OrderIssue> issues;

  bool get isCatalogDrift => issues.any((issue) => issue.lineKey != null);
}

String orderStatusLabel(String status) => switch (status) {
      'open' => 'Terbuka',
      'paid' => 'Lunas',
      'void' => 'Batal',
      'refunded' => 'Refund',
      _ => status,
    };
