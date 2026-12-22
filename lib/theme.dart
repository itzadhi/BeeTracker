import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'styles/tokens.dart';

@immutable
class BeeThemeTokens extends ThemeExtension<BeeThemeTokens> {
  const BeeThemeTokens({
    required this.bg,
    required this.card,
    required this.raised,
    required this.neck,
    required this.textPrimary,
    required this.textSecondary,
    required this.accent,
    required this.positive,
    required this.border,
    required this.pillPrimaryBg,
    required this.pillPrimaryFg,
    required this.pillSecondaryBg,
    required this.pillSecondaryFg,
    required this.inputFill,
    required this.inputBorder,
  });

  final Color bg;
  final Color card;
  final Color raised;
  final Color neck;
  final Color textPrimary;
  final Color textSecondary;
  final Color accent;
  final Color positive;
  final Color border;
  final Color pillPrimaryBg;
  final Color pillPrimaryFg;
  final Color pillSecondaryBg;
  final Color pillSecondaryFg;
  final Color inputFill;
  final Color inputBorder;

  static const light = BeeThemeTokens(
    bg: Color(0xFFF6F6F9),
    card: Color(0xFFFFFFFF),
    raised: Color(0xFFEEEEF3),
    neck: Color(0xFFE4E4EC),
    textPrimary: Color(0xFF111118),
    textSecondary: Color(0xFF6B6B76),
    accent: Color(0xFF5B3DF5),
    positive: Color(0xFF16A34A),
    border: Color(0xFFE4E4EC),
    pillPrimaryBg: Color(0xFF111118),
    pillPrimaryFg: Color(0xFFFFFFFF),
    pillSecondaryBg: Color(0xFFEEEEF3),
    pillSecondaryFg: Color(0xFF111118),
    inputFill: Color(0xFFFFFFFF),
    inputBorder: Color(0xFFD8D8E2),
  );

  static const dark = BeeThemeTokens(
    bg: Color(0xFF0B0B0B),
    card: Color(0xFF161616),
    raised: Color(0xFF1C1C1C),
    neck: Color(0xFF202020),
    textPrimary: Color(0xFFFFFFFF),
    textSecondary: Color(0xFF8A8A8A),
    accent: Color(0xFF5B3DF5),
    positive: Color(0xFF3DDC3D),
    border: Color(0xFF242424),
    pillPrimaryBg: Color(0xFFFFFFFF),
    pillPrimaryFg: Color(0xFF000000),
    pillSecondaryBg: Color(0xFF1C1C1C),
    pillSecondaryFg: Color(0xFFFFFFFF),
    inputFill: Color(0xFF0F0F0F),
    inputBorder: Color(0xFF2A2A2A),
  );

  @override
  BeeThemeTokens copyWith({
    Color? bg,
    Color? card,
    Color? raised,
    Color? neck,
    Color? textPrimary,
    Color? textSecondary,
    Color? accent,
    Color? positive,
    Color? border,
    Color? pillPrimaryBg,
    Color? pillPrimaryFg,
    Color? pillSecondaryBg,
    Color? pillSecondaryFg,
    Color? inputFill,
    Color? inputBorder,
  }) {
    return BeeThemeTokens(
      bg: bg ?? this.bg,
      card: card ?? this.card,
      raised: raised ?? this.raised,
      neck: neck ?? this.neck,
      textPrimary: textPrimary ?? this.textPrimary,
      textSecondary: textSecondary ?? this.textSecondary,
      accent: accent ?? this.accent,
      positive: positive ?? this.positive,
      border: border ?? this.border,
      pillPrimaryBg: pillPrimaryBg ?? this.pillPrimaryBg,
      pillPrimaryFg: pillPrimaryFg ?? this.pillPrimaryFg,
      pillSecondaryBg: pillSecondaryBg ?? this.pillSecondaryBg,
      pillSecondaryFg: pillSecondaryFg ?? this.pillSecondaryFg,
      inputFill: inputFill ?? this.inputFill,
      inputBorder: inputBorder ?? this.inputBorder,
    );
  }

  @override
  BeeThemeTokens lerp(covariant BeeThemeTokens? other, double t) {
    if (other == null) return this;
    return BeeThemeTokens(
      bg: Color.lerp(bg, other.bg, t)!,
      card: Color.lerp(card, other.card, t)!,
      raised: Color.lerp(raised, other.raised, t)!,
      neck: Color.lerp(neck, other.neck, t)!,
      textPrimary: Color.lerp(textPrimary, other.textPrimary, t)!,
      textSecondary: Color.lerp(textSecondary, other.textSecondary, t)!,
      accent: Color.lerp(accent, other.accent, t)!,
      positive: Color.lerp(positive, other.positive, t)!,
      border: Color.lerp(border, other.border, t)!,
      pillPrimaryBg: Color.lerp(pillPrimaryBg, other.pillPrimaryBg, t)!,
      pillPrimaryFg: Color.lerp(pillPrimaryFg, other.pillPrimaryFg, t)!,
      pillSecondaryBg: Color.lerp(pillSecondaryBg, other.pillSecondaryBg, t)!,
      pillSecondaryFg: Color.lerp(pillSecondaryFg, other.pillSecondaryFg, t)!,
      inputFill: Color.lerp(inputFill, other.inputFill, t)!,
      inputBorder: Color.lerp(inputBorder, other.inputBorder, t)!,
    );
  }
}

class BeeTheme {
  static const Color accentPurple = Color(0xFF5B3DF5);
  static const Color honeyGold = accentPurple;
  static const Color hiveBrown = Color(0xFF6B6B76);
  static const Color energyOrange = Color(0xFF3DDC3D);
  static const Color paperIvory = Color(0xFFF6F6F9);
  static const Color textDark = Color(0xFF111118);

  static const Color honeyGoldDark = accentPurple;
  static const Color hiveBrownDark = Color(0xFF8A8A8A);
  static const Color energyOrangeDark = Color(0xFF3DDC3D);

  static BeeThemeTokens tokensOf(BuildContext context) {
    final ext = Theme.of(context).extension<BeeThemeTokens>();
    if (ext != null) return ext;
    return Theme.of(context).brightness == Brightness.dark
        ? BeeThemeTokens.dark
        : BeeThemeTokens.light;
  }

  static ThemeData lightTheme({TargetPlatform? platform, Color? primary}) {
    final base = ThemeData.light(useMaterial3: true);
    final pf = platform ?? defaultTargetPlatform;
    final isIOS = pf == TargetPlatform.iOS || pf == TargetPlatform.macOS;
    const t = BeeThemeTokens.light;
    final accent = primary ?? t.accent;
    final adjusted = BeeTypography.buildBase(base.textTheme, isIOS: isIOS)
        .apply(bodyColor: t.textPrimary, displayColor: t.textPrimary);

    return base.copyWith(
      brightness: Brightness.light,
      colorScheme: base.colorScheme.copyWith(
        brightness: Brightness.light,
        primary: accent,
        onPrimary: Colors.white,
        primaryContainer: accent,
        onPrimaryContainer: Colors.white,
        secondary: t.positive,
        surface: t.card,
        surfaceContainerHighest: t.raised,
        onSurface: t.textPrimary,
        onSurfaceVariant: t.textSecondary,
        outlineVariant: t.border,
      ),
      primaryColor: accent,
      canvasColor: t.bg,
      hintColor: t.textSecondary,
      scaffoldBackgroundColor: t.bg,
      extensions: [t.copyWith(accent: accent)],
      appBarTheme: AppBarTheme(
        backgroundColor: t.bg,
        foregroundColor: t.textPrimary,
        surfaceTintColor: Colors.transparent,
        elevation: 0.0,
        centerTitle: true,
        iconTheme: IconThemeData(color: t.textPrimary),
      ),
      cardTheme: CardThemeData(
        color: t.card,
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
          side: BorderSide(color: t.border, width: 1),
        ),
      ),
      dialogTheme: base.dialogTheme.copyWith(
        backgroundColor: t.card,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
          side: BorderSide(color: t.border),
        ),
        titleTextStyle: adjusted.titleMedium?.copyWith(
          color: t.textPrimary,
          fontWeight: FontWeight.w600,
        ),
        contentTextStyle: adjusted.bodyMedium?.copyWith(color: t.textSecondary),
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: t.card,
        surfaceTintColor: Colors.transparent,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
        ),
      ),
      popupMenuTheme: PopupMenuThemeData(
        color: t.card,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      ),
      listTileTheme: ListTileThemeData(
        dense: true,
        contentPadding: const EdgeInsets.symmetric(horizontal: 12),
        iconColor: t.textPrimary,
        textColor: t.textPrimary,
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: t.raised,
        hintStyle: TextStyle(color: t.textSecondary),
        labelStyle: TextStyle(color: t.textSecondary),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide.none,
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: accent,
          foregroundColor: Colors.white,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(999),
          ),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(foregroundColor: accent),
      ),
      floatingActionButtonTheme: FloatingActionButtonThemeData(
        backgroundColor: accent,
        foregroundColor: Colors.white,
      ),
      switchTheme: SwitchThemeData(
        thumbColor: WidgetStateProperty.resolveWith((states) => Colors.white),
        trackColor: WidgetStateProperty.resolveWith((states) =>
            states.contains(WidgetState.selected) ? accent : t.border),
      ),
      bottomNavigationBarTheme: BottomNavigationBarThemeData(
        selectedItemColor: accent,
        unselectedItemColor: t.textSecondary,
        showUnselectedLabels: true,
        backgroundColor: Colors.transparent,
        elevation: 0,
      ),
      dividerTheme: DividerThemeData(
        color: t.border,
        thickness: 1,
      ),
      iconTheme: IconThemeData(color: t.textPrimary),
      textTheme: adjusted,
    );
  }

  static ThemeData darkTheme({TargetPlatform? platform, Color? primary}) {
    final base = ThemeData.dark(useMaterial3: true);
    final pf = platform ?? defaultTargetPlatform;
    final isIOS = pf == TargetPlatform.iOS || pf == TargetPlatform.macOS;
    const t = BeeThemeTokens.dark;
    final accent = primary ?? t.accent;
    final adjusted = BeeTypography.buildBase(base.textTheme, isIOS: isIOS)
        .apply(bodyColor: t.textPrimary, displayColor: t.textPrimary);

    return base.copyWith(
      brightness: Brightness.dark,
      colorScheme: base.colorScheme.copyWith(
        brightness: Brightness.dark,
        primary: accent,
        onPrimary: Colors.white,
        primaryContainer: accent,
        onPrimaryContainer: Colors.white,
        secondary: t.positive,
        onSecondary: Colors.black,
        surface: t.card,
        surfaceContainerHighest: t.raised,
        onSurface: t.textPrimary,
        onSurfaceVariant: t.textSecondary,
        outlineVariant: t.border,
      ),
      primaryColor: accent,
      canvasColor: t.bg,
      hintColor: t.textSecondary,
      scaffoldBackgroundColor: t.bg,
      extensions: [t.copyWith(accent: accent)],
      appBarTheme: AppBarTheme(
        backgroundColor: t.bg,
        foregroundColor: t.textPrimary,
        surfaceTintColor: Colors.transparent,
        elevation: 0.0,
        centerTitle: true,
        iconTheme: IconThemeData(color: t.textPrimary),
      ),
      floatingActionButtonTheme: FloatingActionButtonThemeData(
        backgroundColor: accent,
        foregroundColor: Colors.white,
      ),
      bottomNavigationBarTheme: BottomNavigationBarThemeData(
        selectedItemColor: accent,
        unselectedItemColor: t.textSecondary,
        showUnselectedLabels: true,
        backgroundColor: Colors.transparent,
        elevation: 0,
      ),
      cardTheme: CardThemeData(
        color: t.card,
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
          side: BorderSide(color: t.border, width: 1),
        ),
      ),
      dialogTheme: base.dialogTheme.copyWith(
        backgroundColor: t.card,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
          side: BorderSide(color: t.border),
        ),
        titleTextStyle: adjusted.titleMedium?.copyWith(
          color: t.textPrimary,
          fontWeight: FontWeight.w600,
        ),
        contentTextStyle: adjusted.bodyMedium?.copyWith(color: t.textSecondary),
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: t.card,
        surfaceTintColor: Colors.transparent,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
        ),
      ),
      popupMenuTheme: PopupMenuThemeData(
        color: t.raised,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      ),
      listTileTheme: ListTileThemeData(
        dense: true,
        contentPadding: const EdgeInsets.symmetric(horizontal: 12),
        iconColor: t.textPrimary,
        textColor: t.textPrimary,
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: t.raised,
        hintStyle: TextStyle(color: t.textSecondary),
        labelStyle: TextStyle(color: t.textSecondary),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide.none,
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: accent,
          foregroundColor: Colors.white,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(999),
          ),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(foregroundColor: accent),
      ),
      switchTheme: SwitchThemeData(
        thumbColor: WidgetStateProperty.resolveWith((states) => Colors.white),
        trackColor: WidgetStateProperty.resolveWith((states) =>
            states.contains(WidgetState.selected) ? accent : t.border),
      ),
      snackBarTheme: SnackBarThemeData(
        backgroundColor: t.raised,
        contentTextStyle: TextStyle(color: t.textPrimary),
      ),
      dividerTheme: DividerThemeData(
        color: t.border,
        thickness: 1,
      ),
      iconTheme: IconThemeData(color: t.textPrimary),
      textTheme: adjusted,
    );
  }
}
