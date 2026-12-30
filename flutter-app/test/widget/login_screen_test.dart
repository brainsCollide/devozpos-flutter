import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' as ui;

import 'package:devoz_pos/core/api/api_models.dart';
import 'package:devoz_pos/core/auth/auth_repository.dart';
import 'package:devoz_pos/core/auth/device_session.dart';
import 'package:devoz_pos/core/database/app_database.dart';
import 'package:devoz_pos/core/errors/app_exception.dart';
import 'package:devoz_pos/features/authentication/application/auth_controller.dart';
import 'package:devoz_pos/features/authentication/presentation/login_screen.dart';

import '../support/fakes.dart';
import '../support/fixtures.dart';
import '../support/widget_harness.dart';

class _LoginHarness {
  _LoginHarness({String? savedBaseUrl, DeviceSession? session}) {
    db = openMemoryDatabase();
    clock = TestClock(fixedNow);
    store = InMemorySessionStore(baseUrl: savedBaseUrl, session: session);
    monitor = FakeNetworkMonitor(online: false);
    gateway = FakeSyncGateway();
    api = FakeDevozApi();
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

  void dispose() {
    container.dispose();
  }

  Future<void> pump(WidgetTester tester, {ui.Size size = const ui.Size(1280, 860)}) async {
    setViewport(tester, size);
    await tester.pumpWidget(scopedHost(container: container, home: const LoginScreen()));
    await pumpFrames(tester);
  }
}

void main() {
  testWidgets('renders the branding, form and server prefill on a tablet', (tester) async {
    final harness = _LoginHarness(savedBaseUrl: 'https://pos.kopisenja.id');
    addTearDown(harness.dispose);

    await harness.pump(tester);

    expect(find.text('Kasir yang tetap jalan saat internet putus.'), findsOneWidget);
    expect(find.text('Masuk sebagai owner'), findsOneWidget);
    expect(find.text('Alamat server'), findsOneWidget);
    expect(find.text('Email owner'), findsOneWidget);
    expect(find.text('Password'), findsOneWidget);
    expect(find.text('Masuk & atur perangkat'), findsOneWidget);

    final serverField = tester.widget<ui.TextField>(textFieldByHint('https://pos.restoran.id'));
    expect(serverField.controller?.text, 'https://pos.kopisenja.id');

    // Password is obscured by default and the visibility toggle reveals it.
    final passwordField = tester.widget<ui.TextField>(textFieldByHint('Password akun owner'));
    expect(passwordField.obscureText, isTrue);
    await tester.tap(find.byTooltip('Tampilkan password'));
    await tester.pump();
    expect(
      tester.widget<ui.TextField>(textFieldByHint('Password akun owner')).obscureText,
      isFalse,
    );
  });

  testWidgets('renders the compact mobile header on phones without overflow', (tester) async {
    final harness = _LoginHarness();
    addTearDown(harness.dispose);

    await harness.pump(tester, size: const ui.Size(412, 915));

    expect(find.text('Masuk sebagai owner'), findsOneWidget);
    expect(find.textContaining('Transaksi tersimpan di perangkat'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('rejects an invalid server address before calling the API', (tester) async {
    final harness = _LoginHarness();
    addTearDown(harness.dispose);
    await harness.pump(tester);

    await tester.enterText(textFieldByHint('https://pos.restoran.id'), 'http://pos.restoran.id');
    await tester.enterText(textFieldByHint('owner@restoran.id'), 'owner@example.id');
    await tester.enterText(textFieldByHint('Password akun owner'), 'rahasia123');
    await tester.ensureVisible(find.text('Masuk & atur perangkat'));
    await tester.tap(find.text('Masuk & atur perangkat'));
    await tester.pump();

    expect(find.textContaining('Alamat server tidak valid'), findsOneWidget);
    expect(harness.api.loginCalls, 0);
  });

  testWidgets('requires email and password', (tester) async {
    final harness = _LoginHarness(savedBaseUrl: 'https://pos.example.id');
    addTearDown(harness.dispose);
    await harness.pump(tester);

    await tester.enterText(textFieldByHint('owner@restoran.id'), 'bukan-email');
    await tester.enterText(textFieldByHint('Password akun owner'), 'rahasia123');
    await tester.ensureVisible(find.text('Masuk & atur perangkat'));
    await tester.tap(find.text('Masuk & atur perangkat'));
    await tester.pump();
    expect(find.text('Masukkan email owner yang valid.'), findsOneWidget);

    await tester.enterText(textFieldByHint('owner@restoran.id'), 'owner@example.id');
    await tester.enterText(textFieldByHint('Password akun owner'), '');
    await tester.tap(find.text('Masuk & atur perangkat'));
    await tester.pump();
    expect(find.text('Password owner wajib diisi.'), findsOneWidget);
    expect(harness.api.loginCalls, 0);
  });

  testWidgets('shows the backend error message when credentials are rejected', (tester) async {
    final harness = _LoginHarness(savedBaseUrl: 'https://pos.example.id');
    addTearDown(harness.dispose);
    harness.api.loginError = const ApiException(401, 'email atau password salah');
    await harness.pump(tester);

    await tester.enterText(textFieldByHint('owner@restoran.id'), 'owner@example.id');
    await tester.enterText(textFieldByHint('Password akun owner'), 'salah');
    await tester.ensureVisible(find.text('Masuk & atur perangkat'));
    await tester.tap(find.text('Masuk & atur perangkat'));
    await tester.pumpAndSettle();

    expect(find.text('email atau password salah'), findsOneWidget);
    expect(harness.api.loginCalls, 1);
    expect(harness.api.lastLoginOrigin.toString(), 'https://pos.example.id');
    expect(harness.api.lastLoginPassword, 'salah');
    expect(harness.container.read(authControllerProvider).value, isA<AuthSignedOut>());
    expect(harness.store.session, isNull);
  });

  testWidgets('successful owner sign-in moves to the provisioning state', (tester) async {
    final harness = _LoginHarness();
    addTearDown(harness.dispose);
    harness.api.loginResult = LoginResponse(token: ownerToken());
    await harness.pump(tester);

    await tester.enterText(textFieldByHint('https://pos.restoran.id'), 'pos.example.id');
    await tester.enterText(textFieldByHint('owner@restoran.id'), 'Owner@Example.id');
    await tester.enterText(textFieldByHint('Password akun owner'), 'rahasia123');
    await tester.ensureVisible(find.text('Masuk & atur perangkat'));
    await tester.tap(find.text('Masuk & atur perangkat'));
    await tester.pumpAndSettle();

    final auth = harness.container.read(authControllerProvider).value;
    expect(auth, isA<AuthOwnerSignedIn>());
    expect((auth as AuthOwnerSignedIn).ownerEmail, 'owner@example.id');
    expect(harness.store.baseUrl, 'https://pos.example.id');
    expect(harness.store.session, isNull, reason: 'owner token stays in memory');
    expect(harness.api.lastLoginEmail, 'owner@example.id');
  });

  testWidgets('shows the expired-session notice after an invalidated device session', (tester) async {
    final expired = fixedNow.subtract(const Duration(hours: 2));
    final harness = _LoginHarness(
      savedBaseUrl: 'https://pos.example.id',
      session: testSession(token: deviceToken(expiresAt: expired), expiresAt: expired),
    );
    addTearDown(harness.dispose);

    await harness.pump(tester);

    expect(find.text('Sesi berakhir'), findsOneWidget);
    expect(find.textContaining('Sesi perangkat sudah berakhir'), findsOneWidget);
    expect(harness.store.session, isNull);
    expect(harness.store.baseUrl, 'https://pos.example.id');
  });
}
