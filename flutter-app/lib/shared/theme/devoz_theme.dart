import 'package:material_ui/material_ui.dart';

/// Single source of truth for the DevOz palette: one brand blue, a deep navy,
/// white/neutral surfaces, and three semantic tones used sparingly.
abstract final class DevozPalette {
  static const Color primary = Color(0xFF1E5BD6);
  static const Color primaryPressed = Color(0xFF1749B3);
  static const Color primaryContainer = Color(0xFFE1EAFF);
  static const Color onPrimaryContainer = Color(0xFF0C2C74);
  static const Color navy = Color(0xFF0C1D42);
  static const Color navySoft = Color(0xFF1B3164);
  static const Color ink = Color(0xFF0E1A30);
  static const Color inkSoft = Color(0xFF56627A);
  static const Color inkFaint = Color(0xFF8B96A9);
  static const Color canvas = Color(0xFFF2F5FA);
  static const Color surface = Color(0xFFFFFFFF);
  static const Color outline = Color(0xFFD4DCE9);
  static const Color outlineSoft = Color(0xFFE4E9F2);
  static const Color neutralContainer = Color(0xFFECF0F7);
}

@immutable
class DevozStatusColors extends ThemeExtension<DevozStatusColors> {
  const DevozStatusColors({
    required this.warning,
    required this.warningContainer,
    required this.onWarningContainer,
    required this.success,
    required this.successContainer,
    required this.onSuccessContainer,
    required this.neutralContainer,
    required this.onNeutralContainer,
  });

  final Color warning;
  final Color warningContainer;
  final Color onWarningContainer;
  final Color success;
  final Color successContainer;
  final Color onSuccessContainer;
  final Color neutralContainer;
  final Color onNeutralContainer;

  static const DevozStatusColors light = DevozStatusColors(
    warning: Color(0xFFB45309),
    warningContainer: Color(0xFFFEF0D5),
    onWarningContainer: Color(0xFF6B3A00),
    success: Color(0xFF0E7C5A),
    successContainer: Color(0xFFDDF4EA),
    onSuccessContainer: Color(0xFF06432F),
    neutralContainer: DevozPalette.neutralContainer,
    onNeutralContainer: Color(0xFF344054),
  );

  @override
  DevozStatusColors copyWith({
    Color? warning,
    Color? warningContainer,
    Color? onWarningContainer,
    Color? success,
    Color? successContainer,
    Color? onSuccessContainer,
    Color? neutralContainer,
    Color? onNeutralContainer,
  }) {
    return DevozStatusColors(
      warning: warning ?? this.warning,
      warningContainer: warningContainer ?? this.warningContainer,
      onWarningContainer: onWarningContainer ?? this.onWarningContainer,
      success: success ?? this.success,
      successContainer: successContainer ?? this.successContainer,
      onSuccessContainer: onSuccessContainer ?? this.onSuccessContainer,
      neutralContainer: neutralContainer ?? this.neutralContainer,
      onNeutralContainer: onNeutralContainer ?? this.onNeutralContainer,
    );
  }

  @override
  DevozStatusColors lerp(ThemeExtension<DevozStatusColors>? other, double t) {
    if (other is! DevozStatusColors) return this;
    return DevozStatusColors(
      warning: Color.lerp(warning, other.warning, t)!,
      warningContainer: Color.lerp(warningContainer, other.warningContainer, t)!,
      onWarningContainer: Color.lerp(onWarningContainer, other.onWarningContainer, t)!,
      success: Color.lerp(success, other.success, t)!,
      successContainer: Color.lerp(successContainer, other.successContainer, t)!,
      onSuccessContainer: Color.lerp(onSuccessContainer, other.onSuccessContainer, t)!,
      neutralContainer: Color.lerp(neutralContainer, other.neutralContainer, t)!,
      onNeutralContainer: Color.lerp(onNeutralContainer, other.onNeutralContainer, t)!,
    );
  }
}

extension DevozThemeContext on BuildContext {
  ColorScheme get colors => Theme.of(this).colorScheme;

  TextTheme get text => Theme.of(this).textTheme;

  DevozStatusColors get statusColors =>
      Theme.of(this).extension<DevozStatusColors>() ?? DevozStatusColors.light;
}

abstract final class DevozTheme {
  static const String headingFont = 'PlusJakartaSans';
  static const String bodyFont = 'Inter';

  static const List<FontFeature> tabular = [FontFeature.tabularFigures()];

  static ThemeData light() {
    const scheme = ColorScheme(
      brightness: Brightness.light,
      primary: DevozPalette.primary,
      onPrimary: Colors.white,
      primaryContainer: DevozPalette.primaryContainer,
      onPrimaryContainer: DevozPalette.onPrimaryContainer,
      secondary: DevozPalette.navy,
      onSecondary: Colors.white,
      secondaryContainer: Color(0xFFE7ECF8),
      onSecondaryContainer: DevozPalette.navy,
      tertiary: Color(0xFF0E7C5A),
      onTertiary: Colors.white,
      tertiaryContainer: Color(0xFFDDF4EA),
      onTertiaryContainer: Color(0xFF06432F),
      error: Color(0xFFC0392B),
      onError: Colors.white,
      errorContainer: Color(0xFFFBE7E4),
      onErrorContainer: Color(0xFF7A1E14),
      surface: DevozPalette.surface,
      onSurface: DevozPalette.ink,
      onSurfaceVariant: DevozPalette.inkSoft,
      surfaceContainerLowest: Color(0xFFFFFFFF),
      surfaceContainerLow: Color(0xFFF9FBFD),
      surfaceContainer: Color(0xFFF1F4FA),
      surfaceContainerHigh: Color(0xFFE9EEF7),
      surfaceContainerHighest: Color(0xFFE1E7F1),
      outline: DevozPalette.outline,
      outlineVariant: DevozPalette.outlineSoft,
      inverseSurface: DevozPalette.ink,
      onInverseSurface: Colors.white,
      inversePrimary: Color(0xFFA9C2FF),
      surfaceTint: Colors.transparent,
      shadow: Colors.black,
      scrim: Color(0xFF0A1120),
    );

    final textTheme = _textTheme();
    final base = ThemeData(
      useMaterial3: true,
      brightness: Brightness.light,
      colorScheme: scheme,
      scaffoldBackgroundColor: DevozPalette.canvas,
      fontFamily: bodyFont,
      textTheme: textTheme,
      splashFactory: InkRipple.splashFactory,
      visualDensity: VisualDensity.standard,
      extensions: const [DevozStatusColors.light],
    );

    final rounded14 = RoundedRectangleBorder(borderRadius: BorderRadius.circular(14));
    final rounded10 = RoundedRectangleBorder(borderRadius: BorderRadius.circular(10));

    return base.copyWith(
      textSelectionTheme: const TextSelectionThemeData(
        cursorColor: DevozPalette.primary,
        selectionColor: Color(0x331E5BD6),
        selectionHandleColor: DevozPalette.primary,
      ),
      appBarTheme: AppBarTheme(
        backgroundColor: DevozPalette.canvas,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        foregroundColor: DevozPalette.ink,
        centerTitle: false,
        titleTextStyle: textTheme.titleLarge,
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: DevozPalette.primary,
          foregroundColor: Colors.white,
          disabledBackgroundColor: const Color(0xFFB9C6E0),
          disabledForegroundColor: Colors.white,
          minimumSize: const Size(64, 52),
          padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 14),
          shape: rounded14,
          elevation: 0,
          textStyle: _buttonText(Colors.white),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: DevozPalette.ink,
          minimumSize: const Size(64, 48),
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
          side: const BorderSide(color: DevozPalette.outline),
          shape: rounded14,
          textStyle: _buttonText(DevozPalette.ink),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: DevozPalette.primary,
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          shape: rounded10,
          textStyle: _buttonText(DevozPalette.primary),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: DevozPalette.surface,
        isDense: false,
        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
        hintStyle: const TextStyle(
          fontFamily: bodyFont,
          fontSize: 15,
          fontWeight: FontWeight.w400,
          color: DevozPalette.inkFaint,
        ),
        prefixIconColor: DevozPalette.inkSoft,
        suffixIconColor: DevozPalette.inkSoft,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: const BorderSide(color: DevozPalette.outline),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: const BorderSide(color: DevozPalette.outline),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: const BorderSide(color: DevozPalette.primary, width: 1.8),
        ),
        errorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: scheme.error, width: 1.4),
        ),
        focusedErrorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: scheme.error, width: 1.8),
        ),
        disabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: const BorderSide(color: DevozPalette.outlineSoft),
        ),
        errorStyle: TextStyle(
          fontFamily: bodyFont,
          fontSize: 13,
          height: 1.35,
          fontWeight: FontWeight.w500,
          color: scheme.error,
        ),
      ),
      cardTheme: CardThemeData(
        color: DevozPalette.surface,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
          side: const BorderSide(color: DevozPalette.outlineSoft),
        ),
      ),
      dividerTheme: const DividerThemeData(
        color: DevozPalette.outlineSoft,
        thickness: 1,
        space: 1,
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: DevozPalette.ink,
        elevation: 0,
        insetPadding: const EdgeInsets.all(16),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        contentTextStyle: const TextStyle(
          fontFamily: bodyFont,
          fontSize: 14,
          height: 1.4,
          fontWeight: FontWeight.w500,
          color: Colors.white,
        ),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: DevozPalette.surface,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
        titleTextStyle: textTheme.headlineSmall,
        contentTextStyle: textTheme.bodyMedium?.copyWith(height: 1.55, color: DevozPalette.inkSoft),
      ),
      bottomSheetTheme: const BottomSheetThemeData(
        backgroundColor: DevozPalette.surface,
        surfaceTintColor: Colors.transparent,
        showDragHandle: true,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
        ),
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: DevozPalette.surface,
        surfaceTintColor: Colors.transparent,
        indicatorColor: DevozPalette.primaryContainer,
        elevation: 0,
        height: 72,
        labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
        iconTheme: WidgetStateProperty.resolveWith((states) {
          final selected = states.contains(WidgetState.selected);
          return IconThemeData(size: 24, color: selected ? DevozPalette.primary : DevozPalette.inkSoft);
        }),
        labelTextStyle: WidgetStateProperty.resolveWith((states) {
          final selected = states.contains(WidgetState.selected);
          return TextStyle(
            fontFamily: bodyFont,
            fontSize: 12,
            fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
            color: selected ? DevozPalette.primary : DevozPalette.inkSoft,
          );
        }),
      ),
      progressIndicatorTheme: const ProgressIndicatorThemeData(
        color: DevozPalette.primary,
        linearTrackColor: DevozPalette.outlineSoft,
      ),
      tooltipTheme: TooltipThemeData(
        decoration: BoxDecoration(
          color: DevozPalette.ink,
          borderRadius: BorderRadius.circular(10),
        ),
        textStyle: const TextStyle(fontFamily: bodyFont, fontSize: 13, color: Colors.white),
      ),
    );
  }

  static TextStyle _buttonText(Color color) => TextStyle(
        fontFamily: bodyFont,
        fontSize: 15,
        fontWeight: FontWeight.w600,
        letterSpacing: 0.1,
        color: color,
      );

  static TextTheme _textTheme() {
    const ink = DevozPalette.ink;
    const soft = DevozPalette.inkSoft;

    TextStyle heading(double size, FontWeight weight, {double height = 1.15, double spacing = -0.4}) {
      return TextStyle(
        fontFamily: headingFont,
        fontSize: size,
        fontWeight: weight,
        height: height,
        letterSpacing: spacing,
        color: ink,
      );
    }

    TextStyle body(double size, FontWeight weight, {double height = 1.5, Color color = ink}) {
      return TextStyle(
        fontFamily: bodyFont,
        fontSize: size,
        fontWeight: weight,
        height: height,
        color: color,
      );
    }

    return TextTheme(
      displayLarge: heading(48, FontWeight.w800, height: 1.05, spacing: -1.5).copyWith(fontFeatures: tabular),
      displayMedium: heading(40, FontWeight.w800, height: 1.06, spacing: -1.2).copyWith(fontFeatures: tabular),
      displaySmall: heading(32, FontWeight.w800, height: 1.1, spacing: -0.8).copyWith(fontFeatures: tabular),
      headlineLarge: heading(28, FontWeight.w800, height: 1.15, spacing: -0.6),
      headlineMedium: heading(24, FontWeight.w700, height: 1.2, spacing: -0.5),
      headlineSmall: heading(20, FontWeight.w700, height: 1.25, spacing: -0.3),
      titleLarge: heading(18, FontWeight.w700, height: 1.3, spacing: -0.2),
      titleMedium: body(16, FontWeight.w600, height: 1.35),
      titleSmall: body(14, FontWeight.w600, height: 1.35),
      bodyLarge: body(16, FontWeight.w400, height: 1.55),
      bodyMedium: body(14, FontWeight.w400, height: 1.5),
      bodySmall: body(14, FontWeight.w400, height: 1.45, color: soft),
      labelLarge: body(15, FontWeight.w600, height: 1.3),
      labelMedium: body(13, FontWeight.w600, height: 1.3, color: soft),
      labelSmall: body(12, FontWeight.w600, height: 1.3, color: soft),
    );
  }
}
