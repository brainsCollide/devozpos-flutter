import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:devoz_pos/app/providers.dart';
import 'package:devoz_pos/core/auth/auth_repository.dart';
import 'package:devoz_pos/core/database/app_database.dart';
import 'package:devoz_pos/core/database/outbox_repository.dart';
import 'package:devoz_pos/core/errors/app_exception.dart';
import 'package:devoz_pos/core/sync/sync_controller.dart';
import 'package:devoz_pos/core/sync/sync_models.dart';
import 'package:devoz_pos/features/authentication/application/auth_controller.dart';

import '../support/fakes.dart';
import '../support/fixtures.dart';

Future<void> _waitFor(bool Function() condition, {Duration timeout = const Duration(seconds: 3)}) async {
  final deadline = DateTime.now().add(timeout);
  while (!condition()) {
    if (DateTime.now().isAfter(deadline)) {
      fail('Timed out waiting for condition');
    }
    await Future<void>.delayed(const Duration(milliseconds: 10));
  }
}

Future<void> _settle([int milliseconds = 40]) => Future<void>.delayed(Duration(milliseconds: milliseconds));

class _Harness {
  _Harness({bool online = true, bool withSession = true}) {
    db = openMemoryDatabase();
    clock = TestClock(fixedNow);
    store = InMemorySessionStore(
      baseUrl: 'https://pos.example.id',
      session: withSession ? testSession() : null,
    );
    monitor = FakeNetworkMonitor(online: online);
    gateway = FakeSyncGateway();
    container = ProviderContainer(
      overrides: [
        appDatabaseProvider.overrideWithValue(db),
        clockProvider.overrideWithValue(clock.call),
        sessionStoreProvider.overrideWithValue(store),
        networkMonitorProvider.overrideWithValue(monitor),
        syncGatewayProvider.overrideWithValue(gateway),
      ],
    );
  }

  late final AppDatabase db;
  late final TestClock clock;
  late final InMemorySessionStore store;
  late final FakeNetworkMonitor monitor;
  late final FakeSyncGateway gateway;
  late final ProviderContainer container;
  ProviderSubscription<SyncUiState>? _syncSub;

  Future<AuthState> start() async {
    final auth = await container.read(authControllerProvider.future);
    _syncSub = container.listen(syncControllerProvider, (previous, next) {});
    return auth;
  }

  OutboxRepository get outbox => container.read(outboxRepositoryProvider);

  void dispose() {
    _syncSub?.close();
    container.dispose();
  }
}

void main() {
  test('does not touch the network when offline and reports skippedOffline on manual sync', () async {
    final harness = _Harness(online: false);
    addTearDown(harness.dispose);

    final auth = await harness.start();
    expect(auth, isA<AuthDeviceBound>());
    await _settle();

    expect(harness.gateway.pullCalls, 0);

    final result = await harness.container.read(syncControllerProvider.notifier).syncNow();

    expect(result, isNull);
    expect(harness.gateway.pullCalls, 0);
    expect(harness.container.read(syncControllerProvider).lastOutcome, SyncRunOutcome.skippedOffline);
    expect(harness.container.read(syncControllerProvider).lastMessage, contains('Tidak ada koneksi internet'));
  });

  test('runs automatically when the app starts and exposes the outcome', () async {
    final harness = _Harness();
    addTearDown(harness.dispose);

    await harness.start();
    await _waitFor(() => harness.gateway.pullCalls == 1);
    await _waitFor(() => harness.container.read(syncControllerProvider).lastOutcome != null);

    expect(harness.container.read(syncControllerProvider).lastOutcome, SyncRunOutcome.success);
    expect(harness.container.read(syncControllerProvider).syncing, isFalse);
    expect(harness.container.read(authControllerProvider).value, isA<AuthDeviceBound>());
  });

  test('connectivity returning triggers sync and drains operations queued while offline', () async {
    final harness = _Harness(online: false);
    addTearDown(harness.dispose);
    await harness.start();
    await _settle();

    final op = await harness.outbox.enqueue(
      deviceId: deviceId,
      type: 'order.create',
      data: {'id': 'order-1', 'employeeId': kasirId},
    );
    expect(await harness.outbox.counts(deviceId: deviceId).then((c) => c.unsynced), 1);

    harness.monitor.setOnline(true);

    await _waitFor(() => harness.gateway.pushCalls.isNotEmpty);
    await _waitFor(() => harness.container.read(syncControllerProvider).syncing == false);

    final counts = await harness.outbox.counts(deviceId: deviceId);
    expect(counts.unsynced, 0);
    expect(counts.synced, 1);
    expect(harness.gateway.lastPushedOps.single.id, op.opId);
  });

  test('a 401 from the server expires the session and clears the stored token', () async {
    final harness = _Harness();
    addTearDown(harness.dispose);
    harness.gateway.pullError = const ApiException(401, 'perangkat dinonaktifkan');

    await harness.start();
    await _waitFor(
      () => harness.container.read(authControllerProvider).value is AuthSessionExpired,
    );

    final auth = harness.container.read(authControllerProvider).value;
    expect(auth, isA<AuthSessionExpired>());
    expect((auth as AuthSessionExpired).message, 'perangkat dinonaktifkan');
    expect(harness.store.session, isNull);
  });

  test('retryOperation re-queues a failed operation and pushes it without a catalog pull', () async {
    final harness = _Harness(online: false);
    addTearDown(harness.dispose);
    await harness.start();
    await _settle();

    final op = await harness.outbox.enqueue(
      deviceId: deviceId,
      type: 'order.create',
      data: {'id': 'order-1'},
    );
    await harness.outbox.markSyncing([op]);
    await harness.outbox.markFailed(sequence: op.sequence, error: 'kesalahan server', now: fixedNow);
    expect((await harness.outbox.counts(deviceId: deviceId)).failed, 1);

    harness.monitor.setOnline(true);
    await _waitFor(() => harness.gateway.pullCalls == 1);
    await _waitFor(() => harness.container.read(syncControllerProvider).syncing == false);
    expect(harness.gateway.pushCalls, isEmpty, reason: 'failed rows are not retried automatically');

    final retried = await harness.container
        .read(syncControllerProvider.notifier)
        .retryOperation(op.opId);

    expect(retried, isTrue);
    await _waitFor(() => harness.gateway.pushCalls.length == 1);
    await _waitFor(() => harness.container.read(syncControllerProvider).syncing == false);

    final counts = await harness.outbox.counts(deviceId: deviceId);
    expect(counts.synced, 1);
    expect(counts.failed, 0);
    expect(harness.gateway.lastPushedOps.single.id, op.opId);
    expect(await harness.outbox.retryFailed('unknown-op'), isFalse);
  });

  test('requires_review operations are not retried by retryOperation', () async {
    final harness = _Harness(online: false);
    addTearDown(harness.dispose);
    await harness.start();
    await _settle();

    final op = await harness.outbox.enqueue(
      deviceId: deviceId,
      type: 'payment.add',
      data: {'id': 'pay-1'},
    );
    await harness.outbox.markSyncing([op]);
    await harness.outbox.markRequiresReview(sequence: op.sequence, error: 'validasi', now: fixedNow);

    final retried = await harness.container
        .read(syncControllerProvider.notifier)
        .retryOperation(op.opId);

    expect(retried, isFalse);
    expect((await harness.outbox.counts(deviceId: deviceId)).requiresReview, 1);
  });
}
