import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' as ui;

import 'package:devoz_pos/app/providers.dart';
import 'package:devoz_pos/core/database/app_database.dart';
import 'package:devoz_pos/features/authentication/presentation/cashier_pin_screen.dart';

import '../support/fakes.dart';
import '../support/fixtures.dart';
import '../support/widget_harness.dart';

class _PinHost extends StatefulWidget {
  const _PinHost();

  @override
  State<_PinHost> createState() => _PinHostState();
}

class _PinHostState extends State<_PinHost> {
  bool? result;

  @override
  ui.Widget build(ui.BuildContext context) {
    return ui.Scaffold(
      body: ui.Center(
        child: ui.Column(
          mainAxisSize: ui.MainAxisSize.min,
          children: [
            ui.Text('hasil: $result'),
            ui.FilledButton(
              onPressed: () async {
                final popped = await ui.Navigator.of(context).push<bool>(
                  ui.MaterialPageRoute(builder: (_) => const CashierPinScreen()),
                );
                if (mounted) setState(() => result = popped);
              },
              child: const ui.Text('buka kasir'),
            ),
          ],
        ),
      ),
    );
  }
}

class _CashierHarness {
  _CashierHarness() {
    db = openMemoryDatabase();
    clock = TestClock(fixedNow);
    store = InMemorySessionStore(baseUrl: 'https://pos.example.id', session: testSession());
    monitor = FakeNetworkMonitor(online: false);
    gateway = FakeSyncGateway();
    container = ProviderContainer(
      overrides: appOverrides(
        db: db,
        clock: clock,
        store: store,
        monitor: monitor,
        gateway: gateway,
        pinVerifier: FakePinVerifier({pin1234Hash: '1234', pin999999Hash: '999999'}),
      ),
    );
  }

  late final AppDatabase db;
  late final TestClock clock;
  late final InMemorySessionStore store;
  late final FakeNetworkMonitor monitor;
  late final FakeSyncGateway gateway;
  late final ProviderContainer container;

  void dispose() => container.dispose();

  Future<void> pump(WidgetTester tester, {ui.Size size = const ui.Size(412, 915)}) async {
    await seedCatalog(db);
    setViewport(tester, size);
    await tester.pumpWidget(scopedHost(container: container, home: const _PinHost()));
    await tester.pump();
  }

  Future<void> open(WidgetTester tester) async {
    await tester.tap(find.text('buka kasir'));
    await tester.pumpAndSettle();
  }

  Future<void> tapPin(WidgetTester tester, String digits) async {
    for (final digit in digits.split('')) {
      await tester.tap(find.text(digit));
      await tester.pump();
    }
  }

  Future<void> confirm(WidgetTester tester, {String label = 'Masuk sebagai kasir'}) async {
    await tester.ensureVisible(find.text(label));
    await tester.tap(find.text(label));
    await tester.pumpAndSettle();
  }
}

void main() {
  testWidgets('lists every active employee role and excludes inactive employees', (tester) async {
    final harness = _CashierHarness();
    addTearDown(harness.dispose);
    await harness.pump(tester);
    await harness.open(tester);

    expect(find.text('Pilih karyawan'), findsOneWidget);
    expect(find.text('Sari'), findsOneWidget);
    expect(find.text('Budi Owner'), findsOneWidget);
    expect(find.text('Andi Pelayan'), findsOneWidget, reason: 'pelayan is synced from the owner dashboard and can sign in');
    expect(find.text('Pelayan'), findsOneWidget);
    expect(find.text('Kasir Lama'), findsNothing, reason: 'inactive employees cannot sign in');
  });

  testWidgets('a pelayan signs in offline and is stored as the active employee', (tester) async {
    final harness = _CashierHarness();
    addTearDown(harness.dispose);
    await harness.pump(tester);
    await harness.open(tester);

    await tester.tap(find.text('Andi Pelayan'));
    await tester.pumpAndSettle();
    expect(find.text('Masuk sebagai pelayan'), findsOneWidget);

    await harness.tapPin(tester, '1234');
    await harness.confirm(tester, label: 'Masuk sebagai pelayan');
    expect(find.text('hasil: true'), findsOneWidget);

    final current = await harness.container.read(cashierRepositoryProvider).getCurrent();
    expect(current?.employeeId, pelayanId);
    expect(current?.name, 'Andi Pelayan');
    expect(current?.role, 'pelayan');
  });

  testWidgets('verifies the PIN offline and returns the selected cashier', (tester) async {
    final harness = _CashierHarness();
    addTearDown(harness.dispose);
    await harness.pump(tester);
    await harness.open(tester);

    await tester.tap(find.text('Sari'));
    await tester.pumpAndSettle();
    expect(find.text('Masukkan PIN'), findsOneWidget);
    expect(find.text('Sari'), findsOneWidget);

    // Wrong PIN keeps the cashier unset and reports remaining attempts.
    await harness.tapPin(tester, '4321');
    await harness.confirm(tester);
    expect(find.text('PIN salah. Sisa percobaan: 4.'), findsOneWidget);
    expect(await harness.container.read(cashierRepositoryProvider).getCurrent(), isNull);

    // Correct PIN selects the cashier and pops with `true`.
    await harness.tapPin(tester, '1234');
    await harness.confirm(tester);
    expect(find.text('hasil: true'), findsOneWidget);

    final current = await harness.container.read(cashierRepositoryProvider).getCurrent();
    expect(current?.employeeId, kasirId);
    expect(current?.name, 'Sari');
    expect(current?.role, 'kasir');
    expect(current?.selectedAt, fixedNow);
  });

  testWidgets('requires 4–6 digits and supports backspace', (tester) async {
    final harness = _CashierHarness();
    addTearDown(harness.dispose);
    await harness.pump(tester);
    await harness.open(tester);
    await tester.tap(find.text('Budi Owner'));
    await tester.pumpAndSettle();

    await harness.tapPin(tester, '123');

    // Fewer than 4 digits keeps the confirm button disabled.
    final confirmButton = tester.widget<ui.FilledButton>(
      find.ancestor(of: find.text('Masuk sebagai owner'), matching: find.byType(ui.FilledButton)),
    );
    expect(confirmButton.onPressed, isNull);

    final semantics = tester.ensureSemantics();
    await tester.tap(find.byIcon(ui.Icons.backspace_outlined));
    await tester.pump();
    expect(find.bySemanticsLabel('2 digit PIN dimasukkan'), findsOneWidget);
    semantics.dispose();

    // After backspace only "12" remains; adding "999" (five digits) is still wrong for the owner.
    await harness.tapPin(tester, '999');
    await harness.confirm(tester, label: 'Masuk sebagai owner');
    expect(find.textContaining('PIN salah'), findsOneWidget);
  });

  testWidgets('locks the keypad after repeated wrong PIN attempts', (tester) async {
    final harness = _CashierHarness();
    addTearDown(harness.dispose);
    await harness.pump(tester);
    await harness.open(tester);
    await tester.tap(find.text('Sari'));
    await tester.pumpAndSettle();

    for (var i = 0; i < 4; i++) {
      await harness.tapPin(tester, '0000');
      await harness.confirm(tester);
      expect(find.textContaining('PIN salah'), findsOneWidget);
    }
    await harness.tapPin(tester, '0000');
    await harness.confirm(tester);

    expect(find.textContaining('Terlalu banyak percobaan'), findsOneWidget);
    expect(await harness.container.read(cashierRepositoryProvider).getCurrent(), isNull);
  });

  testWidgets('an employee without a usable hash cannot sign in', (tester) async {
    final harness = _CashierHarness();
    addTearDown(harness.dispose);
    await harness.pump(tester);
    await harness.db.into(harness.db.cachedEmployees).insert(
          CachedEmployeesCompanion.insert(
            id: 'eeeeeeee-0000-4000-8000-000000000000',
            name: 'Tanpa Hash',
            role: 'kasir',
            active: true,
            pinHash: '',
          ),
        );
    await harness.open(tester);
    await tester.tap(find.text('Tanpa Hash'));
    await tester.pumpAndSettle();
    await harness.tapPin(tester, '1234');
    await harness.confirm(tester);

    expect(find.textContaining('PIN salah'), findsOneWidget);
  });
}
