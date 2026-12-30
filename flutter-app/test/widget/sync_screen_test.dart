import 'package:drift/drift.dart' show OrderingTerm;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' as ui;

import 'package:devoz_pos/app/providers.dart';
import 'package:devoz_pos/core/database/app_database.dart';
import 'package:devoz_pos/core/database/outbox_repository.dart';
import 'package:devoz_pos/core/database/sync_history_repository.dart';
import 'package:devoz_pos/core/errors/app_exception.dart';
import 'package:devoz_pos/core/sync/sync_models.dart';
import 'package:devoz_pos/features/sync_monitoring/presentation/sync_screen.dart';

import '../support/fakes.dart';
import '../support/fixtures.dart';
import '../support/widget_harness.dart';

class _SyncHarness {
  _SyncHarness({bool online = false}) {
    db = openMemoryDatabase();
    clock = TestClock(fixedNow);
    store = InMemorySessionStore(baseUrl: 'https://pos.example.id', session: testSession());
    monitor = FakeNetworkMonitor(online: online);
    gateway = FakeSyncGateway();
    container = ProviderContainer(
      overrides: appOverrides(db: db, clock: clock, store: store, monitor: monitor, gateway: gateway),
    );
  }

  late final AppDatabase db;
  late final TestClock clock;
  late final InMemorySessionStore store;
  late final FakeNetworkMonitor monitor;
  late final FakeSyncGateway gateway;
  late final ProviderContainer container;

  OutboxRepository get outbox => container.read(outboxRepositoryProvider);

  SyncHistoryRepository get history => container.read(syncHistoryRepositoryProvider);

  void dispose() => container.dispose();

  Future<void> pump(WidgetTester tester, {ui.Size size = const ui.Size(1280, 1000)}) async {
    setViewport(tester, size);
    await tester.pumpWidget(
      scopedHost(container: container, home: const ui.Scaffold(body: SyncScreen())),
    );
    await pumpFrames(tester, frames: 12);
  }
}

Future<SyncRunRow?> _latestRun(_SyncHarness harness) {
  return (harness.db.select(harness.db.syncRunRows)
        ..orderBy([(row) => OrderingTerm.desc(row.id)])
        ..limit(1))
      .getSingleOrNull();
}

void main() {
  testWidgets('offline monitor lists the queue by state with honest counts and disabled sync', (tester) async {
    final harness = _SyncHarness();
    addTearDown(harness.dispose);
    final outbox = harness.outbox;

    await outbox.enqueue(deviceId: deviceId, type: 'order.create', data: {'id': 'order-1'});
    final failed = await outbox.enqueue(deviceId: deviceId, type: 'payment.add', data: {'id': 'pay-1'});
    await outbox.markSyncing([failed]);
    await outbox.markFailed(sequence: failed.sequence, error: 'kesalahan server', now: fixedNow);
    final review = await outbox.enqueue(deviceId: deviceId, type: 'order.refund', data: {'id': 'refund-1'});
    await outbox.markSyncing([review]);
    await outbox.markRequiresReview(sequence: review.sequence, error: 'hanya order lunas yang bisa direfund', now: fixedNow);
    final synced = await outbox.enqueue(deviceId: deviceId, type: 'order.create', data: {'id': 'order-0'});
    await outbox.markSyncing([synced]);
    await outbox.markSynced(synced.sequence, fixedNow);

    final runId = await harness.history.startRun(triggerType: 'manual', startedAt: fixedNow);
    await harness.history.finishRun(
      runId: runId,
      summary: SyncRunSummary(
        runId: runId,
        outcome: SyncRunOutcome.success,
        startedAt: fixedNow,
        finishedAt: fixedNow,
        pulledCatalog: true,
        catalogChanged: true,
        pushed: 2,
        applied: 2,
        duplicated: 1,
      ),
    );

    await harness.pump(tester);

    expect(find.text('Sinkronisasi'), findsOneWidget);
    expect(find.text('Mode offline'), findsOneWidget);
    expect(find.text('Perangkat offline'), findsOneWidget);

    // Count tiles.
    expect(find.text('Menunggu'), findsWidgets, reason: 'count tile + pending row pill');
    expect(find.text('Dikirim'), findsOneWidget);
    expect(find.text('Terkirim'), findsOneWidget);
    expect(find.text('Gagal'), findsWidgets, reason: 'count tile + failed row pill');
    expect(find.text('Perlu ditinjau'), findsWidgets);
    expect(find.text('3 belum terkirim'), findsOneWidget);

    // Queue contents: only unsynced operations are listed.
    expect(find.text('Order baru'), findsOneWidget);
    expect(find.text('Pembayaran'), findsOneWidget);
    expect(find.text('Refund'), findsOneWidget);
    expect(find.text('kesalahan server'), findsOneWidget);
    expect(find.text('hanya order lunas yang bisa direfund'), findsOneWidget);
    expect(find.text('Coba lagi'), findsOneWidget, reason: 'only failed operations offer a manual retry');
    expect(find.textContaining('Tidak dikirim ulang otomatis'), findsOneWidget);

    final syncButton = tester.widget<ui.FilledButton>(
      find.ancestor(of: find.text('Sinkronkan sekarang'), matching: find.byType(ui.FilledButton)),
    );
    expect(syncButton.onPressed, isNull);

    // History card.
    expect(find.text('Riwayat sinkronisasi'), findsOneWidget);
    expect(find.text('Manual · katalog diperbarui · 2 diterapkan · 1 duplikat'), findsOneWidget);
    expect(find.text('Berhasil'), findsOneWidget);

    expect(harness.gateway.pullCalls, 0);
    expect(tester.takeException(), isNull);
  });

  testWidgets('connectivity returning drains pending ops, and "Coba lagi" retries only failed ones', (tester) async {
    final harness = _SyncHarness();
    addTearDown(harness.dispose);
    final outbox = harness.outbox;

    final pending = await outbox.enqueue(deviceId: deviceId, type: 'order.create', data: {'id': 'order-1'});
    final failed = await outbox.enqueue(deviceId: deviceId, type: 'payment.add', data: {'id': 'pay-1'});
    await outbox.markSyncing([failed]);
    await outbox.markFailed(sequence: failed.sequence, error: 'kesalahan server', now: fixedNow);

    await harness.pump(tester);
    expect(find.text('Order baru'), findsOneWidget);

    harness.monitor.setOnline(true);
    await pumpFrames(tester, frames: 16);

    // The pending op was pushed automatically; the failed one stayed put.
    expect(harness.gateway.pullCalls, 1);
    expect(harness.gateway.pushCalls, hasLength(1));
    expect(harness.gateway.pushCalls.first.map((op) => op.id).toList(), [pending.opId]);
    expect(find.text('Order baru'), findsNothing);
    expect(find.text('Pembayaran'), findsOneWidget);
    expect(find.text('Coba lagi'), findsOneWidget);

    await tester.ensureVisible(find.text('Coba lagi'));
    await tester.tap(find.text('Coba lagi'));
    await pumpFrames(tester, frames: 16);

    expect(harness.gateway.pushCalls, hasLength(2));
    expect(harness.gateway.pushCalls.last.map((op) => op.id).toList(), [failed.opId]);

    final counts = await outbox.counts(deviceId: deviceId);
    expect(counts.unsynced, 0);
    expect(counts.synced, 2);
    expect(find.text('Coba lagi'), findsNothing);
    expect(find.text('Semua operasi terkirim'), findsOneWidget);
    expect(find.textContaining('Koneksi tersambung'), findsWidgets);

    final latestRun = await _latestRun(harness);
    expect(latestRun?.outcome, 'success');
    expect(latestRun?.appliedCount, 1);
  });

  testWidgets('an expired subscription from the server is surfaced without dropping operations', (tester) async {
    final harness = _SyncHarness(online: true);
    addTearDown(harness.dispose);
    await harness.outbox.enqueue(deviceId: deviceId, type: 'payment.add', data: {'id': 'pay-1'});
    harness.gateway.onPush = (ops) async => throw const ApiException(
          402,
          'masa langganan sudah berakhir; hubungi pemilik untuk memperpanjang',
        );

    await harness.pump(tester);

    expect(find.textContaining('masa langganan sudah berakhir'), findsOneWidget);
    expect(find.text('Pembayaran'), findsOneWidget);
    expect(find.textContaining('belum terkirim'), findsOneWidget);

    final counts = await harness.outbox.counts(deviceId: deviceId);
    expect(counts.pending, 1);
    expect(counts.unsynced, 1);

    final latestRun = await _latestRun(harness);
    expect(latestRun?.outcome, 'subscriptionExpired');
    expect(find.text('Langganan berakhir'), findsOneWidget);
  });

  testWidgets('an empty database shows the "all delivered" empty state', (tester) async {
    final harness = _SyncHarness();
    addTearDown(harness.dispose);
    await harness.pump(tester, size: const ui.Size(412, 915));

    expect(find.text('Semua operasi terkirim'), findsOneWidget);
    expect(find.text('Belum ada riwayat'), findsOneWidget);
    expect(find.text('Kosong'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
