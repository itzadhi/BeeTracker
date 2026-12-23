import 'package:material_ui/material_ui.dart';

/// Central design tokens for BeeTracker's Dark (#0B0B0B) and Light themes.
abstract final class AppTokens {
  // Dark surface palette (pure black / dark cards matching reference UI)
  static const Color darkBackground = Color(0xFF0B0B0B);
  static const Color darkCard = Color(0xFF161616);
  static const Color darkRaised = Color(0xFF1C1C1C);
  static const Color darkInput = Color(0xFF0F0F0F);
  static const Color darkBorder = Color(0xFF2A2A2A);
  static const Color darkDivider = Color(0xFF222222);

  // Light surface palette
  static const Color lightBackground = Color(0xFFF6F7F9);
  static const Color lightCard = Color(0xFFFFFFFF);
  static const Color lightRaised = Color(0xFFEEEFF2);
  static const Color lightInput = Color(0xFFFFFFFF);
  static const Color lightBorder = Color(0xFFE0E2E7);
  static const Color lightDivider = Color(0xFFE6E8EC);

  // Brand & semantic colors
  static const Color accentGreen = Color(0xFF3DDC3D);
  static const Color settingsPurple = Color(0xFF5B3DF5);
  static const Color dangerRed = Color(0xFFEF4444);
  static const Color warningAmber = Color(0xFFF59E0B);

  // Text colors
  static const Color darkTextPrimary = Color(0xFFFFFFFF);
  static const Color darkTextSecondary = Color(0xFF8A8A8A);
  static const Color lightTextPrimary = Color(0xFF111315);
  static const Color lightTextSecondary = Color(0xFF6B7280);

  // Radii & spacing
  static const double radiusSm = 8;
  static const double radiusMd = 16;
  static const double radiusLg = 20;
  static const double radiusPill = 999;

  static const double pagePadding = 16;
  static const double authPadding = 24;
}

@immutable
class BeeColors extends ThemeExtension<BeeColors> {
  const BeeColors({
    required this.background,
    required this.card,
    required this.raised,
    required this.inputFill,
    required this.border,
    required this.divider,
    required this.textPrimary,
    required this.textSecondary,
    required this.accentGreen,
    required this.settingsPurple,
    required this.danger,
    required this.warning,
  });

  final Color background;
  final Color card;
  final Color raised;
  final Color inputFill;
  final Color border;
  final Color divider;
  final Color textPrimary;
  final Color textSecondary;
  final Color accentGreen;
  final Color settingsPurple;
  final Color danger;
  final Color warning;

  static const BeeColors dark = BeeColors(
    background: AppTokens.darkBackground,
    card: AppTokens.darkCard,
    raised: AppTokens.darkRaised,
    inputFill: AppTokens.darkInput,
    border: AppTokens.darkBorder,
    divider: AppTokens.darkDivider,
    textPrimary: AppTokens.darkTextPrimary,
    textSecondary: AppTokens.darkTextSecondary,
    accentGreen: AppTokens.accentGreen,
    settingsPurple: AppTokens.settingsPurple,
    danger: AppTokens.dangerRed,
    warning: AppTokens.warningAmber,
  );

  static const BeeColors light = BeeColors(
    background: AppTokens.lightBackground,
    card: AppTokens.lightCard,
    raised: AppTokens.lightRaised,
    inputFill: AppTokens.lightInput,
    border: AppTokens.lightBorder,
    divider: AppTokens.lightDivider,
    textPrimary: AppTokens.lightTextPrimary,
    textSecondary: AppTokens.lightTextSecondary,
    accentGreen: AppTokens.accentGreen,
    settingsPurple: AppTokens.settingsPurple,
    danger: AppTokens.dangerRed,
    warning: AppTokens.warningAmber,
  );

  @override
  BeeColors copyWith({
    Color? background,
    Color? card,
    Color? raised,
    Color? inputFill,
    Color? border,
    Color? divider,
    Color? textPrimary,
    Color? textSecondary,
    Color? accentGreen,
    Color? settingsPurple,
    Color? danger,
    Color? warning,
  }) {
    return BeeColors(
      background: background ?? this.background,
      card: card ?? this.card,
      raised: raised ?? this.raised,
      inputFill: inputFill ?? this.inputFill,
      border: border ?? this.border,
      divider: divider ?? this.divider,
      textPrimary: textPrimary ?? this.textPrimary,
      textSecondary: textSecondary ?? this.textSecondary,
      accentGreen: accentGreen ?? this.accentGreen,
      settingsPurple: settingsPurple ?? this.settingsPurple,
      danger: danger ?? this.danger,
      warning: warning ?? this.warning,
    );
  }

  @override
  BeeColors lerp(covariant ThemeExtension<BeeColors>? other, double t) {
    if (other is! BeeColors) return this;
    return BeeColors(
      background: Color.lerp(background, other.background, t)!,
      card: Color.lerp(card, other.card, t)!,
      raised: Color.lerp(raised, other.raised, t)!,
      inputFill: Color.lerp(inputFill, other.inputFill, t)!,
      border: Color.lerp(border, other.border, t)!,
      divider: Color.lerp(divider, other.divider, t)!,
      textPrimary: Color.lerp(textPrimary, other.textPrimary, t)!,
      textSecondary: Color.lerp(textSecondary, other.textSecondary, t)!,
      accentGreen: Color.lerp(accentGreen, other.accentGreen, t)!,
      settingsPurple: Color.lerp(settingsPurple, other.settingsPurple, t)!,
      danger: Color.lerp(danger, other.danger, t)!,
      warning: Color.lerp(warning, other.warning, t)!,
    );
  }
}

extension BeeColorsContext on BuildContext {
  BeeColors get beeColors =>
      Theme.of(this).extension<BeeColors>() ?? BeeColors.dark;
}
