/// Returns the current instant. Always injected so tests can control time.
typedef Clock = DateTime Function();

/// Device clock in UTC; every timestamp persisted or sent to the API is UTC.
DateTime utcNow() => DateTime.now().toUtc();
