import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:devoz_pos/core/auth/auth_repository.dart';
import 'package:devoz_pos/features/authentication/application/auth_controller.dart';
import 'package:devoz_pos/features/authentication/presentation/cashier_pin_screen.dart';
import 'package:devoz_pos/features/authentication/presentation/login_screen.dart';
import 'package:devoz_pos/features/dashboard/presentation/dashboard_screen.dart';
import 'package:devoz_pos/features/device/presentation/device_setup_screen.dart';
import 'package:devoz_pos/features/shell/presentation/app_shell.dart';
import 'package:devoz_pos/features/sync_monitoring/presentation/sync_screen.dart';

abstract final class AppRoutes {
  static const String login = '/login';
  static const String deviceSetup = '/setup-device';
  static const String dashboard = '/';
  static const String sync = '/sync';
  static const String cashier = '/cashier';
}

/// Auth-aware navigation:
/// - signed out / expired  → `/login`
/// - owner signed in       → `/setup-device`
/// - device bound          → shell (`/`, `/sync`) and stacked `/cashier`
final routerProvider = Provider<GoRouter>((ref) {
  final refresh = ValueNotifier<int>(0);
  ref.onDispose(refresh.dispose);
  ref.listen(authControllerProvider, (previous, next) => refresh.value++);

  final router = GoRouter(
    initialLocation: AppRoutes.dashboard,
    refreshListenable: refresh,
    redirect: (context, state) {
      final auth = ref.read(authControllerProvider).value;
      final location = state.matchedLocation;
      final atLogin = location == AppRoutes.login;
      final atSetup = location == AppRoutes.deviceSetup;

      if (auth is AuthDeviceBound) {
        return (atLogin || atSetup) ? AppRoutes.dashboard : null;
      }
      if (auth is AuthOwnerSignedIn) {
        return atSetup ? null : AppRoutes.deviceSetup;
      }
      return atLogin ? null : AppRoutes.login;
    },
    routes: [
      GoRoute(
        path: AppRoutes.login,
        builder: (context, state) => const LoginScreen(),
      ),
      GoRoute(
        path: AppRoutes.deviceSetup,
        builder: (context, state) => const DeviceSetupScreen(),
      ),
      GoRoute(
        path: AppRoutes.cashier,
        builder: (context, state) => const CashierPinScreen(),
      ),
      StatefulShellRoute.indexedStack(
        builder: (context, state, navigationShell) => AppShell(navigationShell: navigationShell),
        branches: [
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: AppRoutes.dashboard,
                builder: (context, state) => const DashboardScreen(),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: AppRoutes.sync,
                builder: (context, state) => const SyncScreen(),
              ),
            ],
          ),
        ],
      ),
    ],
  );

  ref.onDispose(router.dispose);
  return router;
});
