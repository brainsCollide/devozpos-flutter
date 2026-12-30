enum SyncRunOutcome {
  success,
  partial,
  networkError,
  sessionExpired,
  subscriptionExpired,
  skippedOffline,
  failed;

  static SyncRunOutcome parse(String value) => SyncRunOutcome.values.firstWhere(
        (outcome) => outcome.name == value,
        orElse: () => SyncRunOutcome.failed,
      );
}

/// Result of one synchronisation run (pull catalog + push outbox batches).
class SyncRunSummary {
  const SyncRunSummary({
    required this.runId,
    required this.outcome,
    required this.startedAt,
    required this.finishedAt,
    this.pulledCatalog = false,
    this.catalogChanged = false,
    this.pushed = 0,
    this.applied = 0,
    this.duplicated = 0,
    this.requeued = 0,
    this.failed = 0,
    this.requiresReview = 0,
    this.message,
  });

  final int runId;
  final SyncRunOutcome outcome;
  final DateTime startedAt;
  final DateTime finishedAt;
  final bool pulledCatalog;
  final bool catalogChanged;
  final int pushed;
  final int applied;
  final int duplicated;
  final int requeued;
  final int failed;
  final int requiresReview;
  final String? message;

  bool get sessionInvalid => outcome == SyncRunOutcome.sessionExpired;
  bool get subscriptionBlocked => outcome == SyncRunOutcome.subscriptionExpired;
  int get unaccepted => failed + requiresReview;
}
