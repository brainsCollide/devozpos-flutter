import 'package:material_ui/material_ui.dart';

import 'package:devoz_pos/shared/theme/devoz_theme.dart';
import 'package:devoz_pos/shared/widgets/section_card.dart';

enum StatTone { neutral, info, warning, danger, success }

/// Metric tile used in the dashboard summary row.
class DashboardStatTile extends StatelessWidget {
  const DashboardStatTile({
    super.key,
    required this.icon,
    required this.label,
    required this.value,
    required this.caption,
    this.tone = StatTone.neutral,
    this.onTap,
  });

  final IconData icon;
  final String label;
  final String value;
  final String caption;
  final StatTone tone;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = context.colors;
    final status = context.statusColors;

    final (Color background, Color foreground) = switch (tone) {
      StatTone.neutral => (DevozPalette.neutralContainer, DevozPalette.inkSoft),
      StatTone.info => (scheme.primaryContainer, scheme.onPrimaryContainer),
      StatTone.warning => (status.warningContainer, status.onWarningContainer),
      StatTone.danger => (scheme.errorContainer, scheme.onErrorContainer),
      StatTone.success => (status.successContainer, status.onSuccessContainer),
    };

    return SectionCard(
      onTap: onTap,
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 40,
                height: 40,
                alignment: Alignment.center,
                decoration: BoxDecoration(color: background, borderRadius: BorderRadius.circular(12)),
                child: Icon(icon, size: 21, color: foreground),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  label,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: context.text.labelMedium?.copyWith(color: DevozPalette.inkSoft, fontSize: 13),
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          Text(
            value,
            style: _valueStyle(context),
          ),
          const SizedBox(height: 4),
          Text(
            caption,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: context.text.bodySmall?.copyWith(color: DevozPalette.inkSoft, fontSize: 13),
          ),
        ],
      ),
    );
  }

  TextStyle? _valueStyle(BuildContext context) {
    return context.text.headlineLarge?.copyWith(
      fontSize: 28,
      fontFeatures: DevozTheme.tabular,
      color: switch (tone) {
        StatTone.danger => context.colors.error,
        StatTone.warning => context.statusColors.onWarningContainer,
        _ => DevozPalette.ink,
      },
    );
  }
}
