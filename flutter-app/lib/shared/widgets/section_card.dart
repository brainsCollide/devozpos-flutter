import 'package:material_ui/material_ui.dart';

import 'package:devoz_pos/shared/theme/devoz_theme.dart';

/// White bordered surface used for every panel in the app.
class SectionCard extends StatelessWidget {
  const SectionCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(20),
    this.color,
    this.borderColor,
    this.radius = 20,
    this.onTap,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;
  final Color? color;
  final Color? borderColor;
  final double radius;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    Widget content = Padding(padding: padding, child: child);
    if (onTap != null) {
      content = InkWell(onTap: onTap, borderRadius: BorderRadius.circular(radius), child: content);
    }
    return DecoratedBox(
      decoration: BoxDecoration(
        color: color ?? DevozPalette.surface,
        borderRadius: BorderRadius.circular(radius),
        border: Border.all(color: borderColor ?? DevozPalette.outlineSoft),
      ),
      child: Material(
        type: MaterialType.transparency,
        child: ClipRRect(borderRadius: BorderRadius.circular(radius), child: content),
      ),
    );
  }
}
