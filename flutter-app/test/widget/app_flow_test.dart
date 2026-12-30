import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' as ui;

import 'package:devoz_pos/app/app.dart';
import 'package:devoz_pos/core/api/api_models.dart';

import '../support/fakes.dart';
import '../support/fixtures.dart';
import '../support/widget_harness.dart';

void main() {
  testWidgets('owner login → device setup → shell → cashier PIN → sign out on a phone', (tester) async {
    final db = openMemoryDatabase();
    final clock = TestClock(fixedNow);
    final store = InMemorySessionStore(baseUrl: 'https://pos.example.id');
    final monitor = FakeNetworkMonitor(online: true);
    final gateway = FakeSyncGateway();
    final api = FakeDevozApi()
      ..loginResult = LoginResponse(token: ownerToken())
      ..outlets = [
        OutletDto(
          id: outletId,
          name: 'Kopi Senja',
          serviceBp: 500,
          taxBp: 1000,
          taxInclusive: false,
          roundTo: 100,
          receiptFooter: '',
        ),
      ]
      ..deviceResult = DeviceRegistrationDto(id: deviceId, token: deviceToken());

    final container = ProviderContainer(
      overrides: appOverrides(
        db: db,
        clock: clock,
        store: store,
        monitor: monitor,
        gateway: gateway,
        api: api,
        pinVerifier: FakePinVerifier({pin1234Hash: '1234'}),
      ),
    );
    addTearDown(container.dispose);
    setViewport(tester, const ui.Size(412, 915));

    await tester.pumpWidget(
      UncontrolledProviderScope(container: container, child: const DevozPosApp()),
    );
    await pumpFrames(tester, frames: 12);

    // 1. Signed out → redirected to login.
    expect(find.text('Masuk sebagai owner'), findsOneWidget);

    await tester.enterText(textFieldByHint('https://pos.restoran.id'), 'https://pos.example.id');
    await tester.enterText(textFieldByHint('owner@restoran.id'), 'owner@example.id');
    await tester.enterText(textFieldByHint('Password akun owner'), 'rahasia123');
    await tester.tap(find.text('Masuk & atur perangkat'));
    await pumpFrames(tester, frames: 16);

    // 2. Owner signed in → device setup lists the outlet for this tenant.
    expect(api.loginCalls, 1);
    expect(find.text('Pilih outlet & nama perangkat'), findsOneWidget);
    expect(find.text('Kopi Senja'), findsOneWidget);

    await tester.enterText(find.byType(ui.TextField), 'Tablet Kasir');
    await tester.ensureVisible(find.text('Daftarkan & mulai'));
    await tester.tap(find.text('Daftarkan & mulai'));
    await pumpFrames(tester, frames: 20);

    // 3. Device bound → shell opens on the dashboard with online identity.
    expect(api.createDeviceCalls, 1);
    expect(store.session?.deviceId, deviceId);
    expect(find.text('Ringkasan'), findsWidgets);
    expect(find.text('Belum ada shift terbuka'), findsOneWidget);
    expect(find.text('Tablet Kasir'), findsWidgets);
    expect(find.text('Online'), findsWidgets);
    expect(gateway.pullCalls, greaterThanOrEqualTo(1));

    // 4. Bottom navigation switches to the sync monitor and back.
    await tester.tap(find.text('Sinkron'));
    await pumpFrames(tester, frames: 16);
    expect(find.text('Sinkronisasi'), findsOneWidget);
    expect(find.text('Semua operasi terkirim'), findsOneWidget);

    await tester.tap(find.text('Ringkasan').last);
    await pumpFrames(tester, frames: 16);
    expect(find.text('Pilih kasir'), findsOneWidget);

    // 5. Cashier sign-in is verified locally, then returns to the dashboard.
    await tester.ensureVisible(find.text('Pilih kasir'));
    await pumpFrames(tester, frames: 8);
    await tester.tap(find.text('Pilih kasir'));
    await pumpFrames(tester, frames: 20);
    expect(find.text('Siapa yang sedang bertugas?'), findsOneWidget);
    expect(find.text('Sari'), findsOneWidget);

    await tester.tap(find.text('Sari'));
    await pumpFrames(tester, frames: 16);
    for (final digit in ['1', '2', '3', '4']) {
      await tester.tap(find.text(digit));
      await tester.pump();
    }
    await tester.ensureVisible(find.text('Masuk sebagai kasir'));
    await tester.tap(find.text('Masuk sebagai kasir'));
    await pumpFrames(tester, frames: 20);

    expect(find.text('Sari'), findsOneWidget);
    expect(find.text('Ganti kasir'), findsOneWidget);
    expect(find.text('bertugas sejak 08:15'), findsOneWidget);

    // 6. Sign out from the phone header menu → back to login, session cleared.
    await tester.tap(find.byTooltip('Menu lainnya'));
    await pumpFrames(tester, frames: 16);
    await tester.tap(find.text('Keluar'));
    await pumpFrames(tester, frames: 16);
    expect(find.text('Keluar dari perangkat?'), findsOneWidget);

    await tester.tap(find.widgetWithText(ui.FilledButton, 'Keluar'));
    await pumpFrames(tester, frames: 20);

    expect(find.text('Masuk sebagai owner'), findsOneWidget);
    expect(store.session, isNull);
    expect(tester.takeException(), isNull);
  });
}
