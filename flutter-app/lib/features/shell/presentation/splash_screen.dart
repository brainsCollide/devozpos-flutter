import 'package:material_ui/material_ui.dart';

import 'package:devoz_pos/shared/theme/devoz_theme.dart';
import 'package:devoz_pos/shared/widgets/app_button.dart';
import 'package:devoz_pos/shared/widgets/devoz_mark.dart';

class SplashScreen extends StatelessWidget {
  const SplashScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const DevozMark(size: 44),
            const SizedBox(height: 28),
            const SizedBox(
              width: 24,
              height: 24,
              child: CircularProgressIndicator(strokeWidth: 2.4),
            ),
            const SizedBox(height: 14),
            Text(
              'Menyiapkan perangkat…',
              style: Theme.of(context).textTheme.bodySmall?.copyWith(color: DevozPalette.inkSoft),
            ),
          ],
        ),
      ),
    );
  }
}

/// Shown when the local session cannot be read at startup.
class StartupErrorScreen extends StatelessWidget {
  const StartupErrorScreen({super.key, required this.message, required this.onRetry});

  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const DevozMark(size: 40),
                const SizedBox(height: 24),
                Text('Aplikasi gagal dimulai', style: context.text.headlineSmall, textAlign: TextAlign.center),
                const SizedBox(height: 8),
                Text(
                  message,
                  textAlign: TextAlign.center,
                  style: context.text.bodyMedium?.copyWith(color: DevozPalette.inkSoft, height: 1.55),
                ),
                const SizedBox(height: 22),
                AppButton(
                  label: 'Coba lagi',
                  icon: Icons.refresh_rounded,
                  onPressed: onRetry,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
