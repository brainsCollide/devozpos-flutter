import 'package:flutter_test/flutter_test.dart';

import 'package:devoz_pos/core/api/api_models.dart';
import 'package:devoz_pos/core/auth/device_session.dart';
import 'package:devoz_pos/core/database/sync_history_repository.dart';
import 'package:devoz_pos/core/errors/app_exception.dart';
import 'package:devoz_pos/core/sync/sync_engine.dart';
import 'package:devoz_pos/core/sync/sync_gateway.dart';
import 'package:devoz_pos/core/sync/sync_models.dart';
import 'package:devoz_pos/features/orders/domain/order_models.dart';

import '../support/fixtures.dart';
import '../support/phase2_support.dart';

/// Scriptable transport so the real [SyncEngine] can run against the real
/// database without a network.
class _Gateway implements SyncGateway {
  Future<PushResponse> Function(List<PushOperation> ops)? onPush;
  int pushCalls = 0;

  @override
  Future<CatalogSnapshot> pull({required Uri origin, required String deviceToken}) async =>
      CatalogSnapshot.fromJson(sampleCatalogJson());

  @override
  Future<PushResponse> push({
    required Uri origin,
    required String deviceToken,
    required List<PushOperation> ops,
  }) {
    pushCalls++;
    final handler = onPush;
    if (handler == null) {
      return Future.value(PushResponse(results: [for (final o in ops) PushResult(id: o.id, ok: true, status: 'applied')]));
    }
    return handler(ops);
  }
}

DeviceSession _session() => DeviceSession(
      baseUrl: 'https://pos.example.test',
      token: 'device-token',
      tenantId: tenantId,
      deviceId: deviceId,
      outletId: outletId,
      deviceName: 'Kasir 1',
      outletName: 'Kopi Senja',
      boundAt: fixedNow,
      expiresAt: fixedNow.add(const Duration(days: 30)),
    );

void main() {
  late Phase2Env env;
  late _Gateway gateway;
  late SyncEngine engine;

  setUp(() async {
    env = Phase2Env.create();
    await env.seed();
    gateway = _Gateway();
    engine = SyncEngine(
      catalog: env.catalog,
      outbox: env.outbox,
      history: SyncHistoryRepository(env.db),
      gateway: gateway,
      clock: env.clock.call,
    );
  });

  tearDown(() => env.close());

  Future<void> placeOrder({String id = 'o1', String device = deviceId}) async {
    await env.orders.placeOrder(
      orderId: id,
      deviceId: device,
      employeeId: kasirId,
      cart: await env.sampleCart(),
      orderType: OrderType.dineIn,
    );
  }

  Future<OrderSyncStatus> statusOf(String id) async => (await env.orders.getOrderDetail(id))!.syncStatus;

  test('an accepted order.create moves the order from pending to synced', () async {
    await placeOrder();
    expect(await statusOf('o1'), OrderSyncStatus.pending);

    final run = await engine.synchronize(session: _session(), trigger: SyncEngine.manualTrigger);

    expect(run.outcome, SyncRunOutcome.success);
    expect(run.pushed, 1);
    expect(run.applied, 1);
    expect(await statusOf('o1'), OrderSyncStatus.synced);
    expect(await env.orders.countUnsyncedOrders(deviceId: deviceId), 0);
  });

  test('REGRESSION: pressing "sync now" right after a failed automatic attempt sends the order immediately', () async {
    await placeOrder();

    gateway.onPush = (ops) async => throw const NetworkException('Tidak dapat terhubung ke server.');
    final failed = await engine.synchronize(session: _session(), trigger: 'connectivity');
    expect(failed.outcome, SyncRunOutcome.networkError);
    expect(await statusOf('o1'), OrderSyncStatus.pending);

    // Only 2 seconds later: still inside the 5 s backoff window.
    env.clock.advance(const Duration(seconds: 2));
    gateway.onPush = null;
    final manual = await engine.synchronize(session: _session(), trigger: SyncEngine.manualTrigger);

    expect(manual.pushed, 1, reason: 'the manual button must not skip an operation that is merely waiting for a retry');
    expect(manual.applied, 1);
    expect(await statusOf('o1'), OrderSyncStatus.synced);
  });

  test('automatic triggers still respect the backoff window', () async {
    await placeOrder();
    gateway.onPush = (ops) async => throw const NetworkException('Tidak dapat terhubung ke server.');
    await engine.synchronize(session: _session(), trigger: 'connectivity');

    env.clock.advance(const Duration(seconds: 2));
    gateway.onPush = null;
    final early = await engine.synchronize(session: _session(), trigger: 'retry', pullCatalog: false);
    expect(early.pushed, 0);
    expect(gateway.pushCalls, 1);

    env.clock.advance(const Duration(seconds: 5));
    final due = await engine.synchronize(session: _session(), trigger: 'retry', pullCatalog: false);
    expect(due.applied, 1);
    expect(await statusOf('o1'), OrderSyncStatus.synced);
  });

  test('a retryable failure keeps the order pending and exposes the reason', () async {
    await placeOrder();
    gateway.onPush = (ops) async => PushResponse(
          results: [for (final o in ops) PushResult(id: o.id, ok: false, error: 'Server sibuk', retry: true)],
        );
    await engine.synchronize(session: _session(), trigger: SyncEngine.manualTrigger);

    final detail = (await env.orders.getOrderDetail('o1'))!;
    expect(detail.syncStatus, OrderSyncStatus.pending);
    expect(detail.syncError, 'Server sibuk');
  });

  test('a permanent rejection becomes "requires review" with the server message', () async {
    await placeOrder();
    gateway.onPush = (ops) async => PushResponse(
          results: [
            for (final o in ops)
              PushResult(id: o.id, ok: false, error: 'data bentrok: nomor struk sudah ada', retry: false),
          ],
        );
    final run = await engine.synchronize(session: _session(), trigger: SyncEngine.manualTrigger);

    expect(run.requiresReview, 1);
    final detail = (await env.orders.getOrderDetail('o1'))!;
    expect(detail.syncStatus, OrderSyncStatus.requiresReview);
    expect(detail.syncError, contains('nomor struk'));
  });

  test('releasing backoff keeps the attempt counter and leaves other devices on their own schedule', () async {
    await placeOrder(id: 'mine');
    await placeOrder(id: 'theirs', device: otherDeviceId);
    gateway.onPush = (ops) async => throw const NetworkException('offline');
    await engine.synchronize(session: _session(), trigger: 'connectivity');

    final theirOp = (await env.outbox.pendingDue(deviceId: otherDeviceId, now: fixedNow, limit: 5)).single;
    final later = fixedNow.add(const Duration(minutes: 5));
    await env.outbox.markPendingRetry(sequence: theirOp.sequence, error: 'offline', nextAttemptAt: later, now: fixedNow);

    expect(await env.outbox.pendingDue(deviceId: deviceId, now: fixedNow, limit: 5), isEmpty, reason: 'mine is waiting');
    expect(await env.outbox.releaseBackoff(deviceId: deviceId), 1);

    final mine = await env.outbox.pendingDue(deviceId: deviceId, now: fixedNow, limit: 5);
    expect(mine.single.attempts, 1, reason: 'the maximum-attempts cap must still apply');
    expect(mine.single.nextAttemptAt, isNull);
    expect(await env.outbox.pendingDue(deviceId: otherDeviceId, now: fixedNow, limit: 5), isEmpty);
  });

  test('the live order list follows the engine without reopening the screen', () async {
    final seen = <OrderSyncStatus>[];
    final sub = env.orders.watchOrders(deviceId: deviceId).listen((list) {
      if (list.isNotEmpty) seen.add(list.first.syncStatus);
    });
    await placeOrder();
    await Future<void>.delayed(const Duration(milliseconds: 60));
    await engine.synchronize(session: _session(), trigger: SyncEngine.manualTrigger);
    await Future<void>.delayed(const Duration(milliseconds: 60));
    await sub.cancel();

    expect(seen.first, OrderSyncStatus.pending);
    expect(seen.last, OrderSyncStatus.synced);
  });
}
