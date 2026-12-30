/// Exponential retry schedule for transient sync failures.
///
/// `delay(attempt) = min(baseDelay × 2^(attempt − 1), maxDelay)`
/// where `attempt` is the 1-based number of attempts already made.
class BackoffPolicy {
  const BackoffPolicy({
    this.baseDelay = const Duration(seconds: 5),
    this.maxDelay = const Duration(minutes: 10),
  });

  final Duration baseDelay;
  final Duration maxDelay;

  Duration delayForAttempt(int attempt) {
    if (attempt <= 0) return Duration.zero;
    final factor = 1 << (attempt - 1).clamp(0, 30);
    final micros = baseDelay.inMicroseconds * factor;
    if (micros >= maxDelay.inMicroseconds) return maxDelay;
    return Duration(microseconds: micros);
  }
}
