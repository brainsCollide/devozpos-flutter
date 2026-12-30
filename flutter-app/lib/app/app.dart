import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart' show GlobalMaterialLocalizations, MaterialApp;

import 'package:devoz_pos/app/router.dart';
import 'package:devoz_pos/core/errors/app_exception.dart';
import 'package:devoz_pos/features/authentication/application/auth_controller.dart';
import 'package:devoz_pos/features/shell/presentation/splash_screen.dart';
import 'package:devoz_pos/shared/theme/devoz_theme.dart';

class DevozPosApp extends ConsumerWidget {
  const DevozPosApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = DevozTheme.light();
    final auth = ref.watch(authControllerProvider);

    const locale = Locale('id');
    const supportedLocales = [Locale('id'), Locale('en')];
    const delegates = GlobalMaterialLocalizations.delegates;

    if (auth.hasError && !auth.hasValue) {
      final error = auth.error;
      return MaterialApp(
        title: 'DevOz POS',
        debugShowCheckedModeBanner: false,
        theme: theme,
        locale: locale,
        supportedLocales: supportedLocales,
        localizationsDelegates: delegates,
        home: StartupErrorScreen(
          message: error is AppException
              ? error.message
              : 'Penyimpanan sesi perangkat tidak dapat dibaca. Coba lagi.',
          onRetry: () => ref.invalidate(authControllerProvider),
        ),
      );
    }

    if (!auth.hasValue) {
      return MaterialApp(
        title: 'DevOz POS',
        debugShowCheckedModeBanner: false,
        theme: theme,
        locale: locale,
        supportedLocales: supportedLocales,
        localizationsDelegates: delegates,
        home: const SplashScreen(),
      );
    }

    return MaterialApp.router(
      title: 'DevOz POS',
      debugShowCheckedModeBanner: false,
      theme: theme,
      routerConfig: ref.watch(routerProvider),
      locale: locale,
      supportedLocales: supportedLocales,
      localizationsDelegates: delegates,
    );
  }
}
