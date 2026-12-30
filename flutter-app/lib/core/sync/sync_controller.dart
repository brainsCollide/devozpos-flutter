import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:devoz_pos/app/providers.dart';
import 'package:devoz_pos/core/auth/auth_repository.dart';
import 'package:devoz_pos/core/auth/device_session.dart';
import 'package:devoz_pos/core/errors/app_exception.dart';
import 'package:devoz_pos/core/sync/backoff.dart';
import 'package:devoz_pos/core/sync/sync_models.dart';
import 'package:devoz_pos/features/authentication/application/auth_controller.dart';

class SyncUiState {
  const SyncUiState({
    this.syncing = false,
    this.lastMessage,
    this.lastOutcome,
  });

  final bool syncing;

  /// Server/network message of the latest run, or an offline notice.
  final String? lastMessage;
  final SyncRunOutcome? lastOutcome;

  SyncUiState copyWith({
    bool? syncing,
    String? lastMessage,
    SyncRunOutcome? lastOutcome,
    bool clearMessage = false,
  }) {
    return SyncUiState(
      syncing: syncing ?? this.syncing,
      lastMessage: clearMessage ? null : (lastMessage ?? this.lastMessage),
      lastOutcome: clearMessage ? null : (lastOutcome ?? this.lastOutcome),
    );
  }
}

/// Drives synchronisation: on app start, when connectivity returns, on a
/// retry timer scheduled from the outbox's `next_attempt_at`, and manually.
final syncControllerProvider = NotifierProvider<SyncController, SyncUiState>(SyncController.new);

class SyncController extends Notifier<SyncUiState> {
  static const BackoffPolicy _networkBackoff = BackoffPolicy(
    baseDelay: Duration(seconds: 15),
    maxDelay: Duration(minutes: 10),
  );

  Timer? _retryTimer;
  int _networkFailures = 0;
  bool _disposed = false;

  @override
  SyncUiState build() {
    ref.onDispose(() {
      _disposed = true;
      _retryTimer?.cancel();
      _retryTimer = null;
    });

    ref.listen(networkStatusProvider, (previous, next) {
      final wasOnline = previous?.value;
      final isOnline = next.value;
      if (isOnline == true && wasOnline == false) {
        _trigger(trigger: 'connectivity');
      }
    });

    ref.listen(authControllerProvider, (previous, next) {
      final wasBound = previous?.value is AuthDeviceBound;
      final isBound = next.value is AuthDeviceBound;
      if (isBound && !wasBound) {
        _networkFailures = 0;
        _trigger(trigger: 'device_bound');
      }
      if (!isBound) {
        _retryTimer?.cancel();
        _retryTimer = null;
      }
    });

    Future<void>.microtask(() => _trigger(trigger: 'app_start'));
    return const SyncUiState();
  }

  DeviceSession? get _session {
    final auth = ref.read(authControllerProvider).value;
    return auth is AuthDeviceBound ? auth.session : null;
  }

  bool get _online => ref.read(networkStatusProvider).value ?? true;

  void _trigger({required String trigger, bool pullCatalog = true}) {
    if (_disposed) return;
    Future<void>.microtask(() async {
      if (_disposed) return;
      final session = _session;
      if (session == null || !_online) return;
      await syncNow(trigger: trigger, pullCatalog: pullCatalog);
    });
  }

  /// Runs one sync pass. Returns null when skipped (offline, not bound, busy).
  Future<SyncRunSummary?> syncNow({
    String trigger = 'manual',
    bool pullCatalog = true,
  }) async {
    if (_disposed || state.syncing) return null;
    final session = _session;
    if (session == null) return null;

    if (!_online) {
      state = state.copyWith(
        lastMessage: 'Tidak ada koneksi internet. Operasi tetap tersimpan di perangkat.',
        lastOutcome: SyncRunOutcome.skippedOffline,
      );
      return null;
    }

    _retryTimer?.cancel();
    _retryTimer = null;
    state = state.copyWith(syncing: true);

    try {
      final summary = await ref.read(syncEngineProvider).synchronize(
            session: session,
            trigger: trigger,
            pullCatalog: pullCatalog,
          );
      if (_disposed) return summary;

      if (summary.sessionInvalid) {
        state = state.copyWith(
          syncing: false,
          lastMessage: summary.message,
          lastOutcome: summary.outcome,
        );
        await ref.read(authControllerProvider.notifier).expireSession(
              summary.message ?? 'Sesi perangkat berakhir. Silakan masuk lagi.',
            );
        return summary;
      }

      _networkFailures = summary.outcome == SyncRunOutcome.networkError ? _networkFailures + 1 : 0;
      state = state.copyWith(
        syncing: false,
        lastMessage: summary.message,
        lastOutcome: summary.outcome,
      );
      await _scheduleNextAttempt(summary);
      return summary;
    } on AppException catch (error) {
      if (!_disposed) {
        state = state.copyWith(syncing: false, lastMessage: error.message);
      }
      await _scheduleNextAttempt(null);
      return null;
    } finally {
      if (!_disposed && state.syncing) {
        state = state.copyWith(syncing: false);
      }
    }
  }

  /// Manual retry for a `failed` operation (not for `requires_review`).
  Future<bool> retryOperation(String opId) async {
    final session = _session;
    if (session == null || _disposed) return false;
    final changed = await ref.read(outboxRepositoryProvider).retryFailed(opId);
    if (changed) {
      await syncNow(trigger: 'manual', pullCatalog: false);
    }
    return changed;
  }

  Future<void> _scheduleNextAttempt(SyncRunSummary? summary) async {
    if (_disposed) return;
    _retryTimer?.cancel();
    _retryTimer = null;
    final session = _session;
    if (session == null) return;

    DateTime? nextOpRetryAt;
    try {
      nextOpRetryAt = await ref.read(outboxRepositoryProvider).nextRetryAt(deviceId: session.deviceId);
    } on Object {
      nextOpRetryAt = null;
    }
    if (_disposed) return;

    if (nextOpRetryAt != null) {
      final now = ref.read(clockProvider)();
      final wait = nextOpRetryAt.difference(now);
      _retryTimer = Timer(
        wait.isNegative ? const Duration(seconds: 1) : wait + const Duration(milliseconds: 250),
        () {
          _retryTimer = null;
          if (!_disposed && _online) {
            syncNow(trigger: 'retry', pullCatalog: false);
          }
        },
      );
      return;
    }

    // No queued operation is waiting, but the catalog pull failed (e.g. the
    // network reports online while the server is unreachable): retry the pull
    // with its own exponential backoff.
    if (summary != null && summary.outcome == SyncRunOutcome.networkError && _networkFailures > 0) {
      final wait = _networkBackoff.delayForAttempt(_networkFailures);
      _retryTimer = Timer(wait, () {
        _retryTimer = null;
        if (!_disposed && _online) {
          syncNow(trigger: 'retry', pullCatalog: true);
        }
      });
    }
  }
}
