import 'package:material_ui/material_ui.dart';

/// Design tokens for the Smart Energy dark-first industrial IoT palette.
abstract final class AppColors {
  // Brand & Primary Actions
  static const Color primaryLime = Color(0xFFB7F34A);
  static const Color primaryLimePressed = Color(0xFFA0DE32);
  static const Color onPrimaryLime = Color(0xFF111318);
  static const Color lightPrimaryAccent = Color(0xFF4B830D);

  // Dark Surfaces (charcoal, never pure black)
  static const Color darkBackground = Color(0xFF111318);
  static const Color darkSurface = Color(0xFF1B1F27);
  static const Color darkSurfaceSecondary = Color(0xFF242A34);
  static const Color darkBorder = Color(0xFF2E3542);
  static const Color darkTextPrimary = Color(0xFFF5F6F8);
  static const Color darkTextSecondary = Color(0xFF9299A5);

  // Light Surfaces
  static const Color lightBackground = Color(0xFFF3F5F9);
  static const Color lightSurface = Color(0xFFFFFFFF);
  static const Color lightSurfaceSecondary = Color(0xFFE9EEF5);
  static const Color lightBorder = Color(0xFFD6DEE9);
  static const Color lightTextPrimary = Color(0xFF12161F);
  static const Color lightTextSecondary = Color(0xFF5A6577);

  // Electrical Metric Accents
  static const Color voltage = Color(0xFFF5D547);
  static const Color current = Color(0xFF55C77A);
  static const Color power = Color(0xFF4A9EFF);
  static const Color powerFactor = Color(0xFFA855F7);

  // Semantic Status Colors
  static const Color success = Color(0xFF22C55E);
  static const Color warning = Color(0xFFF59E0B);
  static const Color error = Color(0xFFEF4444);
  static const Color info = Color(0xFF38BDF8);
}

@immutable
class SmartEnergyPalette extends ThemeExtension<SmartEnergyPalette> {
  const SmartEnergyPalette({
    required this.background,
    required this.surface,
    required this.surfaceSecondary,
    required this.border,
    required this.textPrimary,
    required this.textSecondary,
    required this.accent,
    required this.accentContrast,
    required this.voltage,
    required this.current,
    required this.power,
    required this.powerFactor,
    required this.success,
    required this.warning,
    required this.error,
    required this.info,
  });

  final Color background;
  final Color surface;
  final Color surfaceSecondary;
  final Color border;
  final Color textPrimary;
  final Color textSecondary;
  final Color accent;
  final Color accentContrast;
  final Color voltage;
  final Color current;
  final Color power;
  final Color powerFactor;
  final Color success;
  final Color warning;
  final Color error;
  final Color info;

  static const SmartEnergyPalette dark = SmartEnergyPalette(
    background: AppColors.darkBackground,
    surface: AppColors.darkSurface,
    surfaceSecondary: AppColors.darkSurfaceSecondary,
    border: AppColors.darkBorder,
    textPrimary: AppColors.darkTextPrimary,
    textSecondary: AppColors.darkTextSecondary,
    accent: AppColors.primaryLime,
    accentContrast: AppColors.onPrimaryLime,
    voltage: AppColors.voltage,
    current: AppColors.current,
    power: AppColors.power,
    powerFactor: AppColors.powerFactor,
    success: AppColors.success,
    warning: AppColors.warning,
    error: AppColors.error,
    info: AppColors.info,
  );

  static const SmartEnergyPalette light = SmartEnergyPalette(
    background: AppColors.lightBackground,
    surface: AppColors.lightSurface,
    surfaceSecondary: AppColors.lightSurfaceSecondary,
    border: AppColors.lightBorder,
    textPrimary: AppColors.lightTextPrimary,
    textSecondary: AppColors.lightTextSecondary,
    accent: AppColors.lightPrimaryAccent,
    accentContrast: Colors.white,
    voltage: Color(0xFFB58900),
    current: Color(0xFF1F9D55),
    power: Color(0xFF2563EB),
    powerFactor: Color(0xFF7E22CE),
    success: Color(0xFF16A34A),
    warning: Color(0xFFD97706),
    error: Color(0xFFDC2626),
    info: Color(0xFF0284C7),
  );

  @override
  SmartEnergyPalette copyWith({
    Color? background,
    Color? surface,
    Color? surfaceSecondary,
    Color? border,
    Color? textPrimary,
    Color? textSecondary,
    Color? accent,
    Color? accentContrast,
    Color? voltage,
    Color? current,
    Color? power,
    Color? powerFactor,
    Color? success,
    Color? warning,
    Color? error,
    Color? info,
  }) {
    return SmartEnergyPalette(
      background: background ?? this.background,
      surface: surface ?? this.surface,
      surfaceSecondary: surfaceSecondary ?? this.surfaceSecondary,
      border: border ?? this.border,
      textPrimary: textPrimary ?? this.textPrimary,
      textSecondary: textSecondary ?? this.textSecondary,
      accent: accent ?? this.accent,
      accentContrast: accentContrast ?? this.accentContrast,
      voltage: voltage ?? this.voltage,
      current: current ?? this.current,
      power: power ?? this.power,
      powerFactor: powerFactor ?? this.powerFactor,
      success: success ?? this.success,
      warning: warning ?? this.warning,
      error: error ?? this.error,
      info: info ?? this.info,
    );
  }

  @override
  SmartEnergyPalette lerp(ThemeExtension<SmartEnergyPalette>? other, double t) {
    if (other is! SmartEnergyPalette) return this;
    return SmartEnergyPalette(
      background: Color.lerp(background, other.background, t)!,
      surface: Color.lerp(surface, other.surface, t)!,
      surfaceSecondary: Color.lerp(
        surfaceSecondary,
        other.surfaceSecondary,
        t,
      )!,
      border: Color.lerp(border, other.border, t)!,
      textPrimary: Color.lerp(textPrimary, other.textPrimary, t)!,
      textSecondary: Color.lerp(textSecondary, other.textSecondary, t)!,
      accent: Color.lerp(accent, other.accent, t)!,
      accentContrast: Color.lerp(accentContrast, other.accentContrast, t)!,
      voltage: Color.lerp(voltage, other.voltage, t)!,
      current: Color.lerp(current, other.current, t)!,
      power: Color.lerp(power, other.power, t)!,
      powerFactor: Color.lerp(powerFactor, other.powerFactor, t)!,
      success: Color.lerp(success, other.success, t)!,
      warning: Color.lerp(warning, other.warning, t)!,
      error: Color.lerp(error, other.error, t)!,
      info: Color.lerp(info, other.info, t)!,
    );
  }
}

extension SmartEnergyThemeContext on BuildContext {
  SmartEnergyPalette get palette =>
      Theme.of(this).extension<SmartEnergyPalette>() ?? SmartEnergyPalette.dark;
}
