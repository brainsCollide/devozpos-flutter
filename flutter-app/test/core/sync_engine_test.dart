import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';

import 'package:devoz_pos/core/api/api_models.dart';
import 'package:devoz_pos/core/database/app_database.dart';
import 'package:devoz_pos/core/database/catalog_repository.dart';
import 'package:devoz_pos/core/database/outbox_repository.dart';
import 'package:devoz_pos/core/database/sync_history_repository.dart';
import 'package:devoz_pos/core/errors/app_exception.dart';
import 'package:devoz_pos/core/sync/outbox_state.dart';
import 'package:devoz_pos/core/sync/sync_engine.dart';
import 'package:devoz_pos/core/sync/sync_models.dart';
import 'package:devoz_pos/core/utils/uuid_generator.dart';

import '../support/fakes.dart';
import '../support/fixtures.dart';

Map<String, dynamic> orderData(String orderId) => {
      'id': orderId,
      'employeeId': kasirId,
      'receiptNo': 'K1-0001',
      'serviceBp': 500,
      'taxBp': 1000,
      'taxInclusive': false,
      'roundTo': 100,
      'at': fixedNow.toIso8601String(),
      'items': [
        {'id': '$orderId-item-1', 'productId': coffeeProductId, 'name': 'Kopi Susu', 'price': 20000, 'qty': 2},
      ],
    };

void main() {
  late AppDatabase db;
  late TestClock clock;
  late OutboxRepository outbox;
  late CatalogRepository catalog;
  late SyncHistoryRepository history;
  late FakeSyncGateway gateway;
  late SyncEngine engine;

  SyncEngine buildEngine({int maxAttempts = 8, int batchSize = 100}) {
    return SyncEngine(
      catalog: catalog,
      outbox: outbox,
      history: history,
      gateway: gateway,
      clock: clock.call,
      maxAttempts: maxAttempts,
      batchSize: batchSize,
    );
  }

  setUp(() async {
    db = openMemoryDatabase();
    clock = TestClock(fixedNow);
    outbox = OutboxRepository(db, uuids: const UuidV4Generator(), clock: clock.call);
    catalog = CatalogRepository(db, clock: clock.call);
    history = SyncHistoryRepository(db);
    gateway = FakeSyncGateway();
    engine = buildEngine();
  });

  tearDown(() async {
    await db.close();
  });

  Future<OutboxOperationRow> enqueue(String type, Map<String, dynamic> data, {String? device}) {
    return outbox.enqueue(deviceId: device ?? deviceId, type: type, data: data);
  }

  Future<List<OutboxOperationRow>> rows() async {
    final all = await db.select(db.outboxRows).get();
    return all..sort((a, b) => a.sequence.compareTo(b.sequence));
  }

  test('pulls the catalog and pushes queued operations in sequence order', () async {
    final first = await enqueue('order.create', orderData('order-1'));
    final second = await enqueue('payment.add', {
      'id': 'pay-1',
      'orderId': 'order-1',
      'shiftId': 'shift-1',
      'employeeId': kasirId,
      'method': 'cash',
      'amount': 46200,
      'at': fixedNow.toIso8601String(),
    });

    final summary = await engine.synchronize(session: testSession(), trigger: 'manual');

    expect(summary.outcome, SyncRunOutcome.success);
    expect(summary.pulledCatalog, isTrue);
    expect(summary.catalogChanged, isTrue);
    expect(summary.pushed, 2);
    expect(summary.applied, 2);
    expect(summary.duplicated, 0);
    expect(summary.message, isNull);

    expect(gateway.pullCalls, 1);
    expect(gateway.pushCalls, hasLength(1));
    final pushedOps = gateway.lastPushedOps;
    expect(pushedOps.map((op) => op.id).toList(), [first.opId, second.opId]);
    expect(pushedOps.map((op) => op.type).toList(), ['order.create', 'payment.add']);
    expect(pushedOps.first.data, orderData('order-1'));

    final stored = await rows();
    expect(stored.every((row) => row.state == OutboxState.synced.dbValue), isTrue);
    expect(stored.every((row) => row.syncedAt == fixedNow), isTrue);
    expect(stored.every((row) => row.attempts == 1), isTrue);

    final overview = await catalog.watchOverview().first;
    expect(overview.hasCatalog, isTrue);

    final latestRun = await history.watchLatest().first;
    expect(latestRun?.outcome, 'success');
    expect(latestRun?.pushedCount, 2);
    expect(latestRun?.appliedCount, 2);
    expect(latestRun?.catalogChanged, isTrue);
    expect(latestRun?.finishedAt, fixedNow);
  });

  test('re-sending after a network failure uses the identical stored payload and accepts duplicates', () async {
    final op = await enqueue('order.create', orderData('order-1'));

    gateway.onPush = (ops) async => throw const NetworkException('Tidak dapat terhubung ke server.');
    final firstRun = await engine.synchronize(session: testSession(), trigger: 'manual');

    expect(firstRun.outcome, SyncRunOutcome.networkError);
    expect(firstRun.pushed, 1);
    expect(firstRun.requeued, 1);
    expect(firstRun.message, 'Tidak dapat terhubung ke server.');

    final afterFailure = (await rows()).single;
    expect(afterFailure.state, OutboxState.pending.dbValue);
    expect(afterFailure.attempts, 1);
    expect(afterFailure.lastError, 'Tidak dapat terhubung ke server.');
    expect(afterFailure.nextAttemptAt, fixedNow.add(const Duration(seconds: 5)));
    expect(afterFailure.payloadJson, op.payloadJson);

    // Not due yet: the backoff window has not elapsed.
    final tooEarly = await engine.synchronize(session: testSession(), trigger: 'retry', pullCatalog: false);
    expect(tooEarly.outcome, SyncRunOutcome.success);
    expect(tooEarly.pushed, 0);
    expect(gateway.pushCalls, hasLength(1));

    clock.advance(const Duration(seconds: 5));
    gateway.onPush = (ops) async => PushResponse(
          results: [
            for (final o in ops) PushResult(id: o.id, ok: true, status: 'duplicate'),
          ],
        );
    final secondRun = await engine.synchronize(session: testSession(), trigger: 'retry', pullCatalog: false);

    expect(secondRun.outcome, SyncRunOutcome.success);
    expect(secondRun.pushed, 1);
    expect(secondRun.applied, 0);
    expect(secondRun.duplicated, 1);
    expect(gateway.pushCalls, hasLength(2));

    String serialise(List<PushOperation> ops) => jsonEncode(ops.map((op) => op.toJson()).toList());
    expect(serialise(gateway.pushCalls[1]), serialise(gateway.pushCalls[0]));

    final afterSuccess = (await rows()).single;
    expect(afterSuccess.state, OutboxState.synced.dbValue);
    expect(afterSuccess.attempts, 2);
    expect(afterSuccess.syncedAt, clock());
  });

  test('permanent validation errors become requires_review and are not retried automatically', () async {
    final rejected = await enqueue('payment.add', {'id': 'pay-bad', 'orderId': 'order-1'});
    final accepted = await enqueue('order.create', orderData('order-1'));

    gateway.onPush = (ops) async => PushResponse(
          results: [
            for (final op in ops)
              if (op.id == rejected.opId)
                PushResult(id: op.id, ok: false, error: 'nominal melebihi sisa tagihan', retry: false)
              else
                PushResult(id: op.id, ok: true, status: 'applied'),
          ],
        );

    final firstRun = await engine.synchronize(session: testSession(), trigger: 'manual');
    expect(firstRun.outcome, SyncRunOutcome.partial);
    expect(firstRun.applied, 1);
    expect(firstRun.requiresReview, 1);
    expect(firstRun.failed, 0);

    final stored = await rows();
    final rejectedRow = stored.firstWhere((row) => row.opId == rejected.opId);
    final acceptedRow = stored.firstWhere((row) => row.opId == accepted.opId);
    expect(rejectedRow.state, OutboxState.requiresReview.dbValue);
    expect(rejectedRow.lastError, 'nominal melebihi sisa tagihan');
    expect(rejectedRow.nextAttemptAt, isNull);
    expect(acceptedRow.state, OutboxState.synced.dbValue);

    clock.advance(const Duration(minutes: 30));
    final secondRun = await engine.synchronize(session: testSession(), trigger: 'manual', pullCatalog: false);
    expect(secondRun.outcome, SyncRunOutcome.success);
    expect(secondRun.pushed, 0);
    expect(gateway.pushCalls, hasLength(1));
  });

  test('transient per-op failures back off, exhaust into failed, and recover via manual retry', () async {
    engine = buildEngine(maxAttempts: 2);
    final op = await enqueue('order.create', orderData('order-1'));

    gateway.onPush = (ops) async => PushResponse(
          results: [
            for (final o in ops) PushResult(id: o.id, ok: false, error: 'kesalahan server', retry: true),
          ],
        );

    final first = await engine.synchronize(session: testSession(), trigger: 'manual', pullCatalog: false);
    expect(first.outcome, SyncRunOutcome.partial);
    expect(first.requeued, 1);
    expect(first.failed, 0);

    var row = (await rows()).single;
    expect(row.state, OutboxState.pending.dbValue);
    expect(row.attempts, 1);
    expect(row.nextAttemptAt, fixedNow.add(const Duration(seconds: 5)));

    clock.advance(const Duration(seconds: 5));
    final second = await engine.synchronize(session: testSession(), trigger: 'retry', pullCatalog: false);
    expect(second.outcome, SyncRunOutcome.partial);
    expect(second.failed, 1);
    expect(second.requeued, 0);

    row = (await rows()).single;
    expect(row.state, OutboxState.failed.dbValue);
    expect(row.attempts, 2);
    expect(row.lastError, 'kesalahan server');
    expect(row.nextAttemptAt, isNull);
    expect(await outbox.nextRetryAt(deviceId: deviceId), isNull);

    // Still failed: no automatic pickup even when sync runs again.
    gateway.onPush = null;
    final idle = await engine.synchronize(session: testSession(), trigger: 'manual', pullCatalog: false);
    expect(idle.pushed, 0);

    expect(await outbox.retryFailed(op.opId), isTrue);
    final retried = await engine.synchronize(session: testSession(), trigger: 'manual', pullCatalog: false);
    expect(retried.outcome, SyncRunOutcome.success);
    expect(retried.applied, 1);
    row = (await rows()).single;
    expect(row.state, OutboxState.synced.dbValue);
    expect(row.attempts, 1);
  });

  test('HTTP 402 on push keeps operations pending without consuming attempts', () async {
    final op = await enqueue('payment.add', {'id': 'pay-1', 'orderId': 'order-1'});
    gateway.onPush = (ops) async => throw const ApiException(
          402,
          'masa langganan sudah berakhir; hubungi pemilik untuk memperpanjang',
        );

    final summary = await engine.synchronize(session: testSession(), trigger: 'manual');

    expect(summary.outcome, SyncRunOutcome.subscriptionExpired);
    expect(summary.subscriptionBlocked, isTrue);
    expect(summary.message, contains('masa langganan sudah berakhir'));

    final row = (await rows()).single;
    expect(row.opId, op.opId);
    expect(row.state, OutboxState.pending.dbValue);
    expect(row.attempts, 0);
    expect(row.nextAttemptAt, isNull);
    expect(await outbox.nextRetryAt(deviceId: deviceId), isNull);
  });

  test('HTTP 401 during pull marks the session as expired and does not push', () async {
    final op = await enqueue('order.create', orderData('order-1'));
    gateway.pullError = const ApiException(401, 'perangkat dinonaktifkan');

    final summary = await engine.synchronize(session: testSession(), trigger: 'manual');

    expect(summary.outcome, SyncRunOutcome.sessionExpired);
    expect(summary.sessionInvalid, isTrue);
    expect(summary.message, 'perangkat dinonaktifkan');
    expect(gateway.pushCalls, isEmpty);

    final row = (await rows()).single;
    expect(row.opId, op.opId);
    expect(row.state, OutboxState.pending.dbValue);
    expect(row.attempts, 0);
  });

  test('HTTP 401 during push restores the batch to pending and stops', () async {
    await enqueue('order.create', orderData('order-1'));
    await enqueue('order.create', orderData('order-2'));
    gateway.onPush = (ops) async => throw const ApiException(401, 'belum login');

    final summary = await engine.synchronize(session: testSession(), trigger: 'manual', pullCatalog: false);

    expect(summary.outcome, SyncRunOutcome.sessionExpired);
    for (final row in await rows()) {
      expect(row.state, OutboxState.pending.dbValue);
      expect(row.attempts, 0);
    }
  });

  test('a whole-request rejection (400) flags the batch for review instead of looping', () async {
    await enqueue('order.create', orderData('order-1'));
    await enqueue('order.create', orderData('order-2'));
    gateway.onPush = (ops) async => throw const ApiException(400, 'ops maksimal 100');

    final summary = await engine.synchronize(session: testSession(), trigger: 'manual', pullCatalog: false);

    expect(summary.outcome, SyncRunOutcome.partial);
    expect(summary.requiresReview, 2);
    for (final row in await rows()) {
      expect(row.state, OutboxState.requiresReview.dbValue);
      expect(row.lastError, 'Ditolak server: ops maksimal 100');
    }

    final again = await engine.synchronize(session: testSession(), trigger: 'manual', pullCatalog: false);
    expect(again.pushed, 0);
  });

  test('restart recovery: operations left in syncing by a crash are sent by a new engine instance', () async {
    final first = await enqueue('order.create', orderData('order-1'));
    final second = await enqueue('order.create', orderData('order-2'));

    // Simulate a crash after markSyncing: the app never received a response.
    await outbox.markSyncing([first]);

    gateway.pushCalls.clear();
    final restartedEngine = buildEngine();
    final summary = await restartedEngine.synchronize(session: testSession(), trigger: 'app_start', pullCatalog: false);

    expect(summary.outcome, SyncRunOutcome.success);
    expect(summary.pushed, 2);
    expect(summary.applied, 2);
    expect(gateway.lastPushedOps.map((op) => op.id).toList(), [first.opId, second.opId]);

    final stored = await rows();
    expect(stored.every((row) => row.state == OutboxState.synced.dbValue), isTrue);
  });

  test('batches respect the 100-op limit and stay ordered across batches', () async {
    engine = buildEngine(batchSize: 2);
    final ops = <OutboxOperationRow>[];
    for (var i = 0; i < 3; i++) {
      ops.add(await enqueue('order.create', orderData('order-$i')));
    }

    final summary = await engine.synchronize(session: testSession(), trigger: 'manual', pullCatalog: false);

    expect(summary.outcome, SyncRunOutcome.success);
    expect(summary.pushed, 3);
    expect(summary.applied, 3);
    expect(gateway.pushCalls, hasLength(2));
    expect(gateway.pushCalls[0].map((op) => op.id).toList(), [ops[0].opId, ops[1].opId]);
    expect(gateway.pushCalls[1].map((op) => op.id).toList(), [ops[2].opId]);
  });

  test('concurrent synchronize calls share one run', () async {
    final op = await enqueue('order.create', orderData('order-1'));
    final gate = Completer<void>();
    gateway.onPush = (ops) async {
      await gate.future;
      return PushResponse(results: [PushResult(id: ops.single.id, ok: true, status: 'applied')]);
    };

    final firstFuture = engine.synchronize(session: testSession(), trigger: 'manual');
    final secondFuture = engine.synchronize(session: testSession(), trigger: 'connectivity');

    gate.complete();
    final results = await Future.wait([firstFuture, secondFuture]);

    expect(identical(results[0], results[1]), isTrue);
    expect(gateway.pullCalls, 1);
    expect(gateway.pushCalls, hasLength(1));
    expect(gateway.lastPushedOps.single.id, op.opId);
    expect((await rows()).single.state, OutboxState.synced.dbValue);

    // A later run starts fresh.
    final third = await engine.synchronize(session: testSession(), trigger: 'manual', pullCatalog: false);
    expect(third.outcome, SyncRunOutcome.success);
    expect(gateway.pullCalls, 1);
  });

  test('a missing result for an operation is treated as a transient failure', () async {
    final missing = await enqueue('order.create', orderData('order-1'));
    final answered = await enqueue('order.create', orderData('order-2'));

    gateway.onPush = (ops) async => PushResponse(
          results: [
            PushResult(id: answered.opId, ok: true, status: 'applied'),
          ],
        );

    final summary = await engine.synchronize(session: testSession(), trigger: 'manual', pullCatalog: false);

    expect(summary.outcome, SyncRunOutcome.partial);
    expect(summary.requeued, 1);
    expect(summary.applied, 1);

    final stored = await rows();
    final missingRow = stored.firstWhere((row) => row.opId == missing.opId);
    expect(missingRow.state, OutboxState.pending.dbValue);
    expect(missingRow.lastError, 'Server tidak mengembalikan hasil untuk operasi ini.');
    expect(missingRow.nextAttemptAt, fixedNow.add(const Duration(seconds: 5)));
  });

  test('catalog pull failure aborts the run without touching the outbox', () async {
    final op = await enqueue('order.create', orderData('order-1'));
    gateway.pullError = const NetworkException('Server tidak merespons.', kind: NetworkFailureKind.timeout);

    final summary = await engine.synchronize(session: testSession(), trigger: 'manual');

    expect(summary.outcome, SyncRunOutcome.networkError);
    expect(summary.pulledCatalog, isFalse);
    expect(gateway.pushCalls, isEmpty);

    final row = (await rows()).single;
    expect(row.opId, op.opId);
    expect(row.state, OutboxState.pending.dbValue);
    expect(row.attempts, 0);

    final latestRun = await history.watchLatest().first;
    expect(latestRun?.outcome, 'networkError');
    expect(latestRun?.message, 'Server tidak merespons.');
  });

  test('operations of another device are never pushed by this device', () async {
    await enqueue('order.create', orderData('other-device-order'), device: otherDeviceId);
    final mine = await enqueue('order.create', orderData('mine'));

    final summary = await engine.synchronize(session: testSession(), trigger: 'manual', pullCatalog: false);

    expect(summary.pushed, 1);
    expect(gateway.lastPushedOps.single.id, mine.opId);

    final foreign = (await rows()).firstWhere((row) => row.deviceId == otherDeviceId);
    expect(foreign.state, OutboxState.pending.dbValue);
  });
}
