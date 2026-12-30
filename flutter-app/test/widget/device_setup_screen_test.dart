import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' as ui;

import 'package:devoz_pos/core/api/api_models.dart';
import 'package:devoz_pos/core/auth/auth_repository.dart';
import 'package:devoz_pos/core/database/app_database.dart';
import 'package:devoz_pos/core/errors/app_exception.dart';
import 'package:devoz_pos/features/authentication/application/auth_controller.dart';
import 'package:devoz_pos/features/device/presentation/device_setup_screen.dart';

import '../support/fakes.dart';
import '../support/fixtures.dart';
import '../support/widget_harness.dart';

const String secondOutletId = 'f0f0f0f0-f0f0-4f0f-8f0f-f0f0f0f0f0f0';

OutletDto _outlet({String id = outletId, String name = 'Kopi Senja'}) {
  return OutletDto(
    id: id,
    name: name,
    serviceBp: 500,
    taxBp: 1000,
    taxInclusive: false,
    roundTo: 100,
    receiptFooter: '',
  );
}

class _SetupHarness {
  _SetupHarness() {
    db = openMemoryDatabase();
    clock = TestClock(fixedNow);
    store = InMemorySessionStore(baseUrl: 'https://pos.example.id');
    monitor = FakeNetworkMonitor(online: true);
    gateway = FakeSyncGateway();
    api = FakeDevozApi();
    api.loginResult = LoginResponse(token: ownerToken());
    container = ProviderContainer(
      overrides: appOverrides(db: db, clock: clock, store: store, monitor: monitor, gateway: gateway, api: api),
    );
  }

  late final AppDatabase db;
  late final TestClock clock;
  late final InMemorySessionStore store;
  late final FakeNetworkMonitor monitor;
  late final FakeSyncGateway gateway;
  late final FakeDevozApi api;
  late final ProviderContainer container;

  void dispose() => container.dispose();

  Future<void> signInOwner() async {
    await container.read(authControllerProvider.notifier).signInOwner(
          origin: Uri.parse('https://pos.example.id'),
          email: 'owner@example.id',
          password: 'rahasia123',
        );
  }

  Future<void> pump(WidgetTester tester, {ui.Size size = const ui.Size(900, 1000)}) async {
    setViewport(tester, size);
    await tester.pumpWidget(scopedHost(container: container, home: const DeviceSetupScreen()));
    await pumpFrames(tester);
  }
}

void main() {
  testWidgets('lists outlets, validates the choice and registers the device with the owner token', (tester) async {
    final harness = _SetupHarness();
    addTearDown(harness.dispose);
    await harness.signInOwner();
    harness.api.outlets = [
      _outlet(),
      _outlet(id: secondOutletId, name: 'Kopi Senja Cabang Dua'),
    ];
    harness.api.deviceResult = DeviceRegistrationDto(
      id: deviceId,
      token: deviceToken(outlet: secondOutletId),
    );

    await harness.pump(tester);

    expect(find.text('Pilih outlet & nama perangkat'), findsOneWidget);
    expect(find.text('Kopi Senja'), findsOneWidget);
    expect(find.text('Kopi Senja Cabang Dua'), findsOneWidget);
    expect(find.textContaining('Service 5% · Pajak 10%'), findsNWidgets(2));
    expect(find.textContaining('Masuk sebagai owner@example.id'), findsOneWidget);
    expect(harness.api.outletsCalls, 1);
    expect(harness.api.lastOwnerTokenUsed, harness.api.loginResult!.token);

    // No outlet picked yet (two options) → local validation, no API call.
    await tester.ensureVisible(find.text('Daftarkan & mulai'));
    await tester.tap(find.text('Daftarkan & mulai'));
    await tester.pump();
    expect(find.text('Pilih outlet untuk perangkat ini.'), findsOneWidget);
    expect(harness.api.createDeviceCalls, 0);

    await tester.ensureVisible(find.text('Kopi Senja Cabang Dua'));
    await tester.tap(find.text('Kopi Senja Cabang Dua'));
    await tester.pump();
    await tester.enterText(find.byType(ui.TextField), 'Tablet Kasir Depan');
    await tester.ensureVisible(find.text('Daftarkan & mulai'));
    await tester.tap(find.text('Daftarkan & mulai'));
    await tester.pumpAndSettle();

    expect(harness.api.createDeviceCalls, 1);
    expect(harness.api.lastDeviceOutletId, secondOutletId);
    expect(harness.api.lastDeviceName, 'Tablet Kasir Depan');

    final auth = harness.container.read(authControllerProvider).value;
    expect(auth, isA<AuthDeviceBound>());
    final session = (auth as AuthDeviceBound).session;
    expect(session.deviceId, deviceId);
    expect(session.outletId, secondOutletId);
    expect(session.outletName, 'Kopi Senja Cabang Dua');
    expect(session.deviceName, 'Tablet Kasir Depan');
    expect(harness.store.session?.deviceId, deviceId);
  });

  testWidgets('preselects the only outlet so registration is reachable in fewer taps', (tester) async {
    final harness = _SetupHarness();
    addTearDown(harness.dispose);
    await harness.signInOwner();
    harness.api.outlets = [_outlet()];
    harness.api.deviceResult = DeviceRegistrationDto(id: deviceId, token: deviceToken());

    await harness.pump(tester);

    await tester.enterText(find.byType(ui.TextField), 'Kasir 1');
    await tester.ensureVisible(find.text('Daftarkan & mulai'));
    await tester.tap(find.text('Daftarkan & mulai'));
    await tester.pumpAndSettle();

    expect(harness.api.createDeviceCalls, 1);
    expect(harness.api.lastDeviceOutletId, outletId);
    expect(harness.container.read(authControllerProvider).value, isA<AuthDeviceBound>());
  });

  testWidgets('shows an empty state when the tenant has no outlets', (tester) async {
    final harness = _SetupHarness();
    addTearDown(harness.dispose);
    await harness.signInOwner();
    harness.api.outlets = const [];

    await harness.pump(tester);

    expect(find.text('Belum ada outlet'), findsOneWidget);
  });

  testWidgets('retries the outlet list after a transient failure', (tester) async {
    final harness = _SetupHarness();
    addTearDown(harness.dispose);
    await harness.signInOwner();
    harness.api.outletsError = const ApiException(500, 'Terjadi kesalahan di server.');
    harness.api.outlets = [_outlet()];

    await harness.pump(tester);

    expect(find.text('Terjadi kesalahan di server.'), findsOneWidget);
    harness.api.outletsError = null;
    await tester.tap(find.text('Coba lagi'));
    await tester.pumpAndSettle();

    expect(find.text('Kopi Senja'), findsOneWidget);
    expect(harness.api.outletsCalls, 2);
  });

  testWidgets('returns to sign-in when the owner token is no longer valid', (tester) async {
    final harness = _SetupHarness();
    addTearDown(harness.dispose);
    await harness.signInOwner();
    harness.api.outletsError = const ApiException(401, 'sesi berakhir, silakan login lagi');

    await harness.pump(tester);
    await tester.pumpAndSettle();

    final auth = harness.container.read(authControllerProvider).value;
    expect(auth, isA<AuthSignedOut>());
    expect((auth as AuthSignedOut).message, contains('Sesi owner berakhir'));
  });

  testWidgets('shows the server message when device registration is rejected', (tester) async {
    final harness = _SetupHarness();
    addTearDown(harness.dispose);
    await harness.signInOwner();
    harness.api.outlets = [_outlet()];
    harness.api.deviceError = const ApiException(400, 'data tidak valid atau bentrok');

    await harness.pump(tester);
    await tester.ensureVisible(find.text('Daftarkan & mulai'));
    await tester.tap(find.text('Daftarkan & mulai'));
    await tester.pumpAndSettle();

    expect(find.text('data tidak valid atau bentrok'), findsOneWidget);
    expect(harness.container.read(authControllerProvider).value, isA<AuthOwnerSignedIn>());
    expect(harness.store.session, isNull);
  });

  testWidgets('"Ganti akun" clears the pending owner session', (tester) async {
    final harness = _SetupHarness();
    addTearDown(harness.dispose);
    await harness.signInOwner();
    harness.api.outlets = [_outlet()];

    await harness.pump(tester);
    await tester.tap(find.text('Ganti akun'));
    await tester.pumpAndSettle();

    expect(harness.container.read(authControllerProvider).value, isA<AuthSignedOut>());
    expect(harness.store.baseUrl, 'https://pos.example.id');
  });
}
