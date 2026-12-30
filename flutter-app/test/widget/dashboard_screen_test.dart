import 'package:drift/drift.dart' show Value;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' as ui;

import 'package:devoz_pos/app/providers.dart';
import 'package:devoz_pos/core/database/app_database.dart';
import 'package:devoz_pos/features/authentication/application/auth_controller.dart';
import 'package:devoz_pos/features/dashboard/presentation/dashboard_screen.dart';

import '../support/fakes.dart';
import '../support/fixtures.dart';
import '../support/widget_harness.dart';

class _DashboardHarness {
  _DashboardHarness({bool online = true}) {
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

  void dispose() => container.dispose();

  Future<void> pump(WidgetTester tester, {ui.Size size = const ui.Size(1280, 900)}) async {
    setViewport(tester, size);
    await container.read(authControllerProvider.future);
    await tester.pumpWidget(
      scopedHost(container: container, home: const ui.Scaffold(body: DashboardScreen())),
    );
    await pumpFrames(tester, frames: 14);
  }
}

void main() {
  testWidgets('online tablet dashboard shows device identity, local zeros and the pulled catalog', (tester) async {
    final harness = _DashboardHarness();
    addTearDown(harness.dispose);
    await harness.pump(tester);

    expect(find.text('Ringkasan'), findsOneWidget);
    expect(find.textContaining('Rabu, 30 Desember 2026'), findsOneWidget);
    expect(find.textContaining('Kopi Senja'), findsWidgets);

    // Shift hero + local-only numbers (nothing fabricated from the server).
    expect(find.text('Belum ada shift terbuka'), findsOneWidget);
    expect(find.text('Belum dibuka'), findsOneWidget);
    expect(find.text('Rp 0'), findsOneWidget);
    expect(find.text('0 transaksi · data lokal perangkat'), findsOneWidget);

    // Stat tiles.
    expect(find.text('Transaksi hari ini'), findsOneWidget);
    expect(find.text('Order lunas · lokal di perangkat'), findsOneWidget);
    expect(find.text('Menunggu sinkron'), findsOneWidget);
    expect(find.text('Semua operasi sudah terkirim'), findsOneWidget);
    expect(find.text('Katalog produk'), findsOneWidget);
    expect(find.textContaining('versi'), findsWidgets);

    // Cashier + device cards.
    expect(find.text('Kasir aktif'), findsOneWidget);
    expect(find.text('Belum dipilih'), findsOneWidget);
    expect(find.text('Pilih kasir'), findsOneWidget);
    expect(find.text('Perangkat'), findsOneWidget);
    expect(find.text('Tablet Kasir'), findsOneWidget);
    expect(find.text('33333333'), findsOneWidget, reason: 'short device id');
    expect(find.text('26 Okt 2027'), findsOneWidget, reason: 'token expiry (fixedNow + 300 days)');

    // Sync card reflects the automatic pull.
    expect(harness.gateway.pullCalls, 1);
    expect(find.text('Online'), findsOneWidget);
    expect(find.text('Belum pernah'), findsNothing);
    expect(find.textContaining('2 produk · 2 kategori'), findsOneWidget);
    expect(find.textContaining('2 diterapkan'), findsNothing, reason: 'pull-only run applies no ops');
    expect(find.text('Sinkronkan sekarang'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('phone dashboard fits a 412px viewport with cached data only', (tester) async {
    final harness = _DashboardHarness(online: false);
    addTearDown(harness.dispose);
    await seedCatalog(harness.db);

    await harness.pump(tester, size: const ui.Size(412, 915));

    expect(find.text('Mode offline'), findsOneWidget);
    expect(find.textContaining('Transaksi tetap tersimpan di perangkat'), findsOneWidget);
    expect(find.text('Rp 0'), findsOneWidget);
    expect(find.text('Belum dipilih'), findsOneWidget);
    expect(find.textContaining('versi'), findsWidgets);
    expect(find.textContaining('Sinkron baru saja'), findsOneWidget);
    expect(harness.gateway.pullCalls, 0);
    expect(harness.gateway.pushCalls, isEmpty);

    final syncButton = tester.widget<ui.FilledButton>(
      find.ancestor(of: find.text('Sinkronkan sekarang'), matching: find.byType(ui.FilledButton)),
    );
    expect(syncButton.onPressed, isNull, reason: 'manual sync is disabled while offline');
    expect(tester.takeException(), isNull);
  });

  testWidgets('pending and failed operations are counted from the outbox', (tester) async {
    final harness = _DashboardHarness(online: false);
    addTearDown(harness.dispose);
    await seedCatalog(harness.db);
    final outbox = harness.container.read(outboxRepositoryProvider);

    await outbox.enqueue(deviceId: deviceId, type: 'order.create', data: {'id': 'order-1'});
    final failed = await outbox.enqueue(deviceId: deviceId, type: 'payment.add', data: {'id': 'pay-1'});
    await outbox.markSyncing([failed]);
    await outbox.markFailed(sequence: failed.sequence, error: 'kesalahan server', now: fixedNow);
    final review = await outbox.enqueue(deviceId: deviceId, type: 'order.refund', data: {'id': 'refund-1'});
    await outbox.markSyncing([review]);
    await outbox.markRequiresReview(sequence: review.sequence, error: 'ditolak', now: fixedNow);

    await harness.pump(tester, size: const ui.Size(412, 915));

    expect(find.text('3'), findsWidgets);
    expect(find.text('1 gagal · 1 perlu ditinjau'), findsOneWidget);
    expect(find.text('Lihat antrean (3)'), findsOneWidget);
  });

  testWidgets('active cashier and an open shift are shown from local state', (tester) async {
    final harness = _DashboardHarness(online: false);
    addTearDown(harness.dispose);
    await seedCatalog(harness.db);
    await harness.container.read(cashierRepositoryProvider).select(
          employeeId: kasirId,
          name: 'Sari',
          role: 'kasir',
        );
    await harness.db.into(harness.db.shifts).insert(
          ShiftsCompanion.insert(
            id: 'shift-open',
            outletId: outletId,
            employeeId: kasirId,
            openingCash: 300000,
            openedAt: fixedNow.subtract(const Duration(hours: 1)),
            countedCash: const Value(null),
            closedAt: const Value(null),
            closedBy: const Value(null),
            updatedAt: fixedNow,
          ),
        );

    await harness.pump(tester);

    expect(find.text('Shift sedang berjalan'), findsOneWidget);
    expect(find.text('Aktif'), findsOneWidget);
    expect(find.text('Dibuka 07:15 · modal awal Rp 300.000'), findsOneWidget);
    expect(find.text('Sari'), findsOneWidget);
    expect(find.text('Kasir'), findsOneWidget);
    expect(find.text('bertugas sejak 08:15'), findsOneWidget);
    expect(find.text('Ganti kasir'), findsOneWidget);
  });

  testWidgets('grace and expired subscription states surface honest warnings', (tester) async {
    final harness = _DashboardHarness(online: false);
    addTearDown(harness.dispose);
    await seedCatalog(harness.db);

    await harness.db.into(harness.db.cachedSubscriptions).insertOnConflictUpdate(
          CachedSubscriptionsCompanion.insert(
            id: const Value(1),
            plan: 'kasir',
            until: DateTime.utc(2026, 12, 1),
            graceUntil: DateTime.utc(2027, 1, 3),
            graceDays: 7,
            state: 'grace',
            daysLeft: 4,
            syncedAt: fixedNow,
          ),
        );

    await harness.pump(tester);
    expect(find.text('Masa tenggang langganan'), findsOneWidget);
    expect(find.textContaining('Masa tenggang berakhir 3 Jan 2027'), findsOneWidget);

    await (harness.db.update(harness.db.cachedSubscriptions)..where((t) => t.id.equals(1))).write(
      CachedSubscriptionsCompanion(
        state: const Value('expired'),
        daysLeft: const Value(0),
      ),
    );
    await pumpFrames(tester);

    expect(find.text('Langganan berakhir'), findsOneWidget);
    expect(find.textContaining('server menolak sinkronisasi'), findsOneWidget);
    expect(find.text('Masa tenggang langganan'), findsNothing);
  });

  testWidgets('a device token close to expiry is flagged on the device card', (tester) async {
    final expiring = fixedNow.add(const Duration(days: 10));
    final harness = _DashboardHarness(online: false);
    addTearDown(harness.dispose);
    await seedCatalog(harness.db);
    harness.store.session = testSession(token: deviceToken(expiresAt: expiring), expiresAt: expiring);

    await harness.pump(tester);

    expect(find.text('Segera berakhir'), findsOneWidget);
    expect(find.text('9 Jan 2027'), findsOneWidget);
  });
}
