import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:devoz_pos/app/providers.dart';
import 'package:devoz_pos/core/auth/pin_verifier.dart';
import 'package:devoz_pos/core/database/app_database.dart';
import 'package:devoz_pos/shared/theme/devoz_theme.dart';

import 'fakes.dart';

List<Override> appOverrides({
  required AppDatabase db,
  required TestClock clock,
  required InMemorySessionStore store,
  required FakeNetworkMonitor monitor,
  required FakeSyncGateway gateway,
  FakeDevozApi? api,
  PinVerifier? pinVerifier,
}) {
  return [
    appDatabaseProvider.overrideWithValue(db),
    clockProvider.overrideWithValue(clock.call),
    sessionStoreProvider.overrideWithValue(store),
    networkMonitorProvider.overrideWithValue(monitor),
    syncGatewayProvider.overrideWithValue(gateway),
    if (api != null) devozApiProvider.overrideWithValue(api),
    if (pinVerifier != null) pinVerifierProvider.overrideWithValue(pinVerifier),
  ];
}

/// Material host with the real DevOz theme and Indonesian framework strings.
Widget materialHost({required Widget home}) {
  return MaterialApp(
    title: 'DevOz POS',
    debugShowCheckedModeBanner: false,
    theme: DevozTheme.light(),
    locale: const Locale('id'),
    supportedLocales: const [Locale('id'), Locale('en')],
    localizationsDelegates: GlobalMaterialLocalizations.delegates,
    home: home,
  );
}

Widget scopedHost({required ProviderContainer container, required Widget home}) {
  return UncontrolledProviderScope(container: container, child: materialHost(home: home));
}

/// Pins a logical viewport size (devicePixelRatio 1.0) for responsive tests.
void setViewport(WidgetTester tester, Size size) {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

Finder textFieldByHint(String hint) {
  return find.byWidgetPredicate(
    (widget) => widget is TextField && widget.decoration?.hintText == hint,
  );
}

/// Pumps a fixed number of frames, letting async drift/stream work settle.
Future<void> pumpFrames(WidgetTester tester, {int frames = 8, Duration step = const Duration(milliseconds: 40)}) async {
  for (var i = 0; i < frames; i++) {
    await tester.pump(step);
  }
}
