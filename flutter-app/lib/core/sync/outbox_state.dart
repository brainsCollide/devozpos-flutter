/// Lifecycle of a queued operation.
enum OutboxState {
  pending,
  syncing,
  synced,
  failed,
  requiresReview;

  String get dbValue => switch (this) {
        OutboxState.pending => 'pending',
        OutboxState.syncing => 'syncing',
        OutboxState.synced => 'synced',
        OutboxState.failed => 'failed',
        OutboxState.requiresReview => 'requires_review',
      };

  static OutboxState parse(String value) => switch (value) {
        'pending' => OutboxState.pending,
        'syncing' => OutboxState.syncing,
        'synced' => OutboxState.synced,
        'failed' => OutboxState.failed,
        'requires_review' => OutboxState.requiresReview,
        _ => OutboxState.pending,
      };

  bool get isUnsynced => this != OutboxState.synced;

  /// States that will not be retried without an explicit user action.
  bool get needsAttention => this == OutboxState.failed || this == OutboxState.requiresReview;
}

class OutboxCounts {
  const OutboxCounts({
    this.pending = 0,
    this.syncing = 0,
    this.synced = 0,
    this.failed = 0,
    this.requiresReview = 0,
  });

  final int pending;
  final int syncing;
  final int synced;
  final int failed;
  final int requiresReview;

  int get unsynced => pending + syncing + failed + requiresReview;
  int get total => unsynced + synced;

  static OutboxCounts fromStates(Iterable<OutboxState> states) {
    var pending = 0, syncing = 0, synced = 0, failed = 0, requiresReview = 0;
    for (final state in states) {
      switch (state) {
        case OutboxState.pending:
          pending++;
        case OutboxState.syncing:
          syncing++;
        case OutboxState.synced:
          synced++;
        case OutboxState.failed:
          failed++;
        case OutboxState.requiresReview:
          requiresReview++;
      }
    }
    return OutboxCounts(
      pending: pending,
      syncing: syncing,
      synced: synced,
      failed: failed,
      requiresReview: requiresReview,
    );
  }
}
