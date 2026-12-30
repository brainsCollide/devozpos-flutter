// Renders the Phase 1 screens to PNGs in `docs/screenshots/` using the
// headless Flutter test renderer. Run with:
//
//   flutter test tool/screenshots/capture_screenshots.dart
//
// It lives outside `test/` so the normal `flutter test` run stays free of
// environment-specific image comparisons.
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart' show RenderRepaintBoundary;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:devoz_pos/app/app.dart';
import 'package:devoz_pos/app/providers.dart';
import 'package:devoz_pos/core/api/api_models.dart';
import 'package:devoz_pos/core/auth/device_session.dart';
import 'package:devoz_pos/core/database/app_database.dart';
import 'package:devoz_pos/features/authentication/application/auth_controller.dart';

import '../../test/support/fakes.dart';
import '../../test/support/fixtures.dart';
import '../../test/support/widget_harness.dart';

const String _outDir = 'docs/screenshots';

Future<void> _loadFonts() async {
  await _registerFont('PlusJakartaSans', const [
    'assets/fonts/PlusJakartaSans-Medium.ttf',
    'assets/fonts/PlusJakartaSans-SemiBold.ttf',
    'assets/fonts/PlusJakartaSans-Bold.ttf',
    'assets/fonts/PlusJakartaSans-ExtraBold.ttf',
  ]);
  await _registerFont('Inter', const [
    'assets/fonts/Inter-Regular.ttf',
    'assets/fonts/Inter-Medium.ttf',
    'assets/fonts/Inter-SemiBold.ttf',
  ]);

  final flutterRoot = Platform.environment['FLUTTER_ROOT'];
  if (flutterRoot != null) {
    final iconFont = File('$flutterRoot/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf');
    if (iconFont.existsSync()) {
      final loader = FontLoader('MaterialIcons')..addFont(Future.value(ByteData.sublistView(iconFont.readAsBytesSync())));
      await loader.load();
    }
  }
}

Future<void> _registerFont(String family, List<String> paths) async {
  final loader = FontLoader(family);
  for (final path in paths) {
    final bytes = File(path).readAsBytesSync();
    loader.addFont(Future.value(ByteData.sublistView(bytes)));
  }
  await loader.load();
}

/// Renders the current tree at [size] and writes it to [name].
Future<void> _capture(WidgetTester tester, String name, Size size, {int frames = 16}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);

  for (var i = 0; i < frames; i++) {
    await tester.pump(const Duration(milliseconds: 40));
  }

  final boundary = tester.renderObject<RenderRepaintBoundary>(find.byKey(const ValueKey('screenshot-root')));
  await tester.runAsync(() async {
    final image = await boundary.toImage(pixelRatio: 1.0);
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    image.dispose();
    final file = File('$_outDir/$name.png')..createSync(recursive: true);
    file.writeAsBytesSync(data!.buffer.asUint8List());
  });
}

Widget _appRoot(ProviderContainer container) {
  return RepaintBoundary(
    key: const ValueKey('screenshot-root'),
    child: UncontrolledProviderScope(container: container, child: const DevozPosApp()),
  );
}

class _Stage {
  _Stage({bool online = true, DeviceSession? session}) {
    db = openMemoryDatabase();
    clock = TestClock(fixedNow);
    store = InMemorySessionStore(baseUrl: 'https://pos.example.id', session: session);
    monitor = FakeNetworkMonitor(online: online);
    gateway = FakeSyncGateway();
    api = FakeDevozApi()
      ..loginResult = LoginResponse(token: ownerToken())
      ..outlets = [
        OutletDto(
          id: outletId,
          name: 'Kopi Senja',
          serviceBp: 500,
          taxBp: 1000,
          taxInclusive: false,
          roundTo: 100,
          receiptFooter: 'Terima kasih sudah mampir!',
        ),
      ]
      ..deviceResult = DeviceRegistrationDto(id: deviceId, token: deviceToken());
    container = ProviderContainer(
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
  }

  late final AppDatabase db;
  late final TestClock clock;
  late final InMemorySessionStore store;
  late final FakeNetworkMonitor monitor;
  late final FakeSyncGateway gateway;
  late final FakeDevozApi api;
  late final ProviderContainer container;

  Future<void> settleAuth() => container.read(authControllerProvider.future);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(_loadFonts);

  testWidgets('login phone', (tester) async {
    final stage = _Stage(session: null);
    addTearDown(stage.container.dispose);
    await stage.settleAuth();
    await tester.pumpWidget(_appRoot(stage.container));
    await _capture(tester, '01-login-phone', const Size(412, 915));
  });

  testWidgets('login tablet', (tester) async {
    final stage = _Stage(session: null);
    addTearDown(stage.container.dispose);
    await stage.settleAuth();
    await tester.pumpWidget(_appRoot(stage.container));
    await _capture(tester, '02-login-tablet', const Size(1280, 860));
  });

  testWidgets('device setup', (tester) async {
    final stage = _Stage(session: null);
    addTearDown(stage.container.dispose);
    await stage.container.read(authControllerProvider.notifier).signInOwner(
          origin: Uri.parse('https://pos.example.id'),
          email: 'owner@kopisenja.id',
          password: 'rahasia123',
        );
    await tester.pumpWidget(_appRoot(stage.container));
    await _capture(tester, '03-device-setup-tablet', const Size(1100, 900));
  });

  testWidgets('dashboard tablet online', (tester) async {
    final stage = _Stage(session: testSession());
    addTearDown(stage.container.dispose);
    await stage.settleAuth();
    await tester.pumpWidget(_appRoot(stage.container));
    await _capture(tester, '04-dashboard-tablet-online', const Size(1280, 900), frames: 20);
  });

  testWidgets('dashboard phone offline with queued operations', (tester) async {
    final stage = _Stage(online: false, session: testSession());
    addTearDown(stage.container.dispose);
    await seedCatalog(stage.db);
    final outbox = stage.container.read(outboxRepositoryProvider);
    await outbox.enqueue(deviceId: deviceId, type: 'order.create', data: {'id': 'order-1'});
    final failed = await outbox.enqueue(deviceId: deviceId, type: 'payment.add', data: {'id': 'pay-1'});
    await outbox.markSyncing([failed]);
    await outbox.markFailed(sequence: failed.sequence, error: 'Total pembayaran tidak cocok.', now: fixedNow);
    await stage.settleAuth();
    await tester.pumpWidget(_appRoot(stage.container));
    await _capture(tester, '05-dashboard-phone-offline', const Size(412, 915), frames: 20);
  });

  testWidgets('sync monitor tablet', (tester) async {
    final stage = _Stage(online: false, session: testSession());
    addTearDown(stage.container.dispose);
    await seedCatalog(stage.db);
    final outbox = stage.container.read(outboxRepositoryProvider);
    await outbox.enqueue(deviceId: deviceId, type: 'order.create', data: {'id': 'order-1'});
    final failed = await outbox.enqueue(deviceId: deviceId, type: 'payment.add', data: {'id': 'pay-1'});
    await outbox.markSyncing([failed]);
    await outbox.markFailed(sequence: failed.sequence, error: 'Total pembayaran tidak cocok.', now: fixedNow);
    await stage.settleAuth();
    await tester.pumpWidget(_appRoot(stage.container));
    for (var i = 0; i < 12; i++) {
      await tester.pump(const Duration(milliseconds: 40));
    }
    await tester.tap(find.text('Sinkron').first);
    await _capture(tester, '06-sync-monitor-tablet', const Size(1280, 900), frames: 20);
  });

  testWidgets('cashier PIN phone', (tester) async {
    final stage = _Stage(session: testSession());
    addTearDown(stage.container.dispose);
    await stage.settleAuth();
    await tester.pumpWidget(_appRoot(stage.container));
    for (var i = 0; i < 20; i++) {
      await tester.pump(const Duration(milliseconds: 40));
    }
    await tester.ensureVisible(find.text('Pilih kasir'));
    for (var i = 0; i < 8; i++) {
      await tester.pump(const Duration(milliseconds: 40));
    }
    await tester.tap(find.text('Pilih kasir'));
    for (var i = 0; i < 16; i++) {
      await tester.pump(const Duration(milliseconds: 40));
    }
    await tester.tap(find.text('Sari'));
    await _capture(tester, '07-cashier-pin-phone', const Size(412, 915), frames: 20);
  });
}
