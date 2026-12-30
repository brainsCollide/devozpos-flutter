import 'package:material_ui/material_ui.dart';

import 'package:devoz_pos/shared/theme/devoz_theme.dart';

enum AppButtonVariant { primary, secondary, ghost, danger, onBrand }

/// Primary action button with an inline loading state and large touch target.
class AppButton extends StatelessWidget {
  const AppButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.loading = false,
    this.icon,
    this.variant = AppButtonVariant.primary,
    this.expand = true,
    this.compact = false,
  });

  final String label;
  final VoidCallback? onPressed;
  final bool loading;
  final IconData? icon;
  final AppButtonVariant variant;
  final bool expand;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final effectiveOnPressed = loading ? null : onPressed;
    final minHeight = compact ? 44.0 : 52.0;

    final Widget child = Row(
      mainAxisSize: expand ? MainAxisSize.max : MainAxisSize.min,
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        if (loading)
          SizedBox(
            width: 18,
            height: 18,
            child: CircularProgressIndicator(
              strokeWidth: 2.2,
              color: _foreground(scheme, disabled: effectiveOnPressed == null),
            ),
          )
        else if (icon != null)
          Icon(icon, size: 20),
        if (loading || icon != null) const SizedBox(width: 10),
        Flexible(
          child: Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.center,
          ),
        ),
      ],
    );

    final padded = Padding(
      padding: EdgeInsets.symmetric(horizontal: compact ? 16 : 22, vertical: compact ? 10 : 14),
      child: child,
    );

    Widget button;
    switch (variant) {
      case AppButtonVariant.primary:
      case AppButtonVariant.danger:
      case AppButtonVariant.onBrand:
        button = FilledButton(
          onPressed: effectiveOnPressed,
          style: _filledStyle(scheme),
          child: padded,
        );
      case AppButtonVariant.secondary:
        button = OutlinedButton(
          onPressed: effectiveOnPressed,
          style: OutlinedButton.styleFrom(
            foregroundColor: DevozPalette.ink,
            minimumSize: Size(64, minHeight),
            padding: EdgeInsets.zero,
            side: const BorderSide(color: DevozPalette.outline),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
            textStyle: TextStyle(
              fontFamily: DevozTheme.bodyFont,
              fontSize: compact ? 14 : 15,
              fontWeight: FontWeight.w600,
              color: effectiveOnPressed == null ? DevozPalette.inkFaint : DevozPalette.ink,
            ),
          ),
          child: padded,
        );
      case AppButtonVariant.ghost:
        button = TextButton(
          onPressed: effectiveOnPressed,
          style: TextButton.styleFrom(
            foregroundColor: DevozPalette.primary,
            minimumSize: Size(48, minHeight),
            padding: EdgeInsets.zero,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
            textStyle: TextStyle(
              fontFamily: DevozTheme.bodyFont,
              fontSize: compact ? 14 : 15,
              fontWeight: FontWeight.w600,
              color: DevozPalette.primary,
            ),
          ),
          child: padded,
        );
    }

    if (!expand) return button;
    return SizedBox(width: double.infinity, child: button);
  }

  ButtonStyle _filledStyle(ColorScheme scheme) {
    final Color background;
    final Color foreground;
    final Color disabledBackground;
    switch (variant) {
      case AppButtonVariant.danger:
        background = scheme.error;
        foreground = scheme.onError;
        disabledBackground = const Color(0xFFE3B5B0);
      case AppButtonVariant.onBrand:
        background = Colors.white;
        foreground = DevozPalette.primary;
        disabledBackground = const Color(0xFFC9D6F0);
      case AppButtonVariant.primary:
      case AppButtonVariant.secondary:
      case AppButtonVariant.ghost:
        background = DevozPalette.primary;
        foreground = Colors.white;
        disabledBackground = const Color(0xFFB9C6E0);
    }
    return FilledButton.styleFrom(
      backgroundColor: background,
      foregroundColor: foreground,
      disabledBackgroundColor: disabledBackground,
      disabledForegroundColor: variant == AppButtonVariant.onBrand ? DevozPalette.inkFaint : Colors.white,
      minimumSize: Size(64, compact ? 44 : 52),
      padding: EdgeInsets.zero,
      elevation: 0,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      textStyle: TextStyle(
        fontFamily: DevozTheme.bodyFont,
        fontSize: compact ? 14 : 15,
        fontWeight: FontWeight.w600,
        letterSpacing: 0.1,
        color: foreground,
      ),
    );
  }

  Color _foreground(ColorScheme scheme, {required bool disabled}) {
    if (variant == AppButtonVariant.onBrand) {
      return disabled ? DevozPalette.inkFaint : DevozPalette.primary;
    }
    if (variant == AppButtonVariant.secondary || variant == AppButtonVariant.ghost) {
      return DevozPalette.inkSoft;
    }
    return Colors.white;
  }
}
