import 'package:material_ui/material_ui.dart';

import 'package:devoz_pos/shared/theme/devoz_theme.dart';

enum NoticeTone { neutral, info, warning, danger, success }

/// Inline banner for offline mode, subscription warnings and errors.
class InlineNotice extends StatelessWidget {
  const InlineNotice({
    super.key,
    required this.message,
    this.tone = NoticeTone.neutral,
    this.icon = Icons.info_outline_rounded,
    this.title,
    this.action,
  });

  final String message;
  final NoticeTone tone;
  final IconData icon;
  final String? title;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final status = context.statusColors;

    final (Color background, Color foreground) = switch (tone) {
      NoticeTone.neutral => (status.neutralContainer, status.onNeutralContainer),
      NoticeTone.info => (scheme.primaryContainer, scheme.onPrimaryContainer),
      NoticeTone.warning => (status.warningContainer, status.onWarningContainer),
      NoticeTone.danger => (scheme.errorContainer, scheme.onErrorContainer),
      NoticeTone.success => (status.successContainer, status.onSuccessContainer),
    };

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      decoration: BoxDecoration(color: background, borderRadius: BorderRadius.circular(16)),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 1),
            child: Icon(icon, size: 20, color: foreground),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (title != null) ...[
                  Text(
                    title!,
                    style: TextStyle(
                      fontFamily: DevozTheme.bodyFont,
                      fontSize: 14,
                      height: 1.35,
                      fontWeight: FontWeight.w600,
                      color: foreground,
                    ),
                  ),
                  const SizedBox(height: 2),
                ],
                Text(
                  message,
                  style: TextStyle(
                    fontFamily: DevozTheme.bodyFont,
                    fontSize: 14,
                    height: 1.5,
                    fontWeight: title == null ? FontWeight.w500 : FontWeight.w400,
                    color: foreground,
                  ),
                ),
                if (action != null) ...[const SizedBox(height: 10), action!],
              ],
            ),
          ),
        ],
      ),
    );
  }
}
