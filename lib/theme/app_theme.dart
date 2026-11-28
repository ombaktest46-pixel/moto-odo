import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

class AppColors {
  AppColors._();

  static const Color primary = Color(0xFF2E7D64);
  static const Color active = Color(0xFF49CDA5);
  static const Color surface = Color(0xFF0F1A1A);
  static const Color surface2 = Color(0xFF1E2728);
  static const Color background = Color(0xFF0B1112);
  static const Color accent = Color(0xFFF59E52);
  static const Color info = Color(0xFF4C9EFF);
  static const Color success = Color(0xFF34C759);
  static const Color warning = Color(0xFFE6A23C);
  static const Color danger = Color(0xFFEF5350);
  static const Color text = Color(0xFFF1F5F4);
  static const Color secondary = Color(0xFFB2C2BE);
  static const Color muted = Color(0xFF708781);

  static const Color glassSurface = Color(0xEB0F1A1A);
  static const Color subtleBorder = Color(0x1AF1F5F4);
  static const Color mapGridLine = Color(0xFF1E3234);
  static const Color warmRoad = Color(0xFFF0C285);

  static Color alpha(Color color, double opacity) {
    final int a = (opacity.clamp(0.0, 1.0) * 255).round();
    return color.withAlpha(a);
  }
}

class AppSpacing {
  AppSpacing._();

  static const List<double> scale = <double>[4, 8, 12, 16, 20, 24, 32];
  static const double s4 = 4.0;
  static const double s8 = 8.0;
  static const double s12 = 12.0;
  static const double s16 = 16.0;
  static const double s20 = 20.0;
  static const double s24 = 24.0;
  static const double s32 = 32.0;

  static const double gutter = 16.0;
  static const double gap = 8.0;
  static const double strokeWidth = 1.8;
  static const double iconSize = 24.0;
  static const double minTouchTarget = 48.0;
}

class AppRadius {
  AppRadius._();

  static const double small = 10.0;
  static const double tile = 14.0;
  static const double panel = 18.0;
  static const double pill = 99.0;

  static BorderRadius get smallBorder => BorderRadius.circular(small);
  static BorderRadius get tileBorder => BorderRadius.circular(tile);
  static BorderRadius get panelBorder => BorderRadius.circular(panel);
  static BorderRadius get pillBorder => BorderRadius.circular(pill);
}

class AppMotion {
  AppMotion._();

  static const Duration press = Duration(milliseconds: 120);
  static const Duration page = Duration(milliseconds: 220);
  static const Duration gauge = Duration(milliseconds: 280);
  static const Duration fuel = Duration(milliseconds: 400);
  static const Duration odometer = Duration(milliseconds: 450);
  static const Duration splash = Duration(milliseconds: 650);

  static bool shouldReduce(BuildContext context, {bool userPreference = false}) {
    return userPreference || MediaQuery.disableAnimationsOf(context);
  }
}

class AppLayout {
  AppLayout._();

  static const double gutter = 16.0;
  static const double gap = 8.0;
  static const double headerHeight = 144.0;
  static const double subHeaderHeight = 120.0;
  static const double heroRowMinHeight = 152.0;
  static const double maintenanceTileHeight = 64.0;
  static const double weeklyCardMinHeight = 104.0;
  static const double mapCardHeight = 144.0;
  static const double chartCardHeight = 144.0;
  static const double bottomNavHeight = 64.0;
  static const double settingsRowMinHeight = 60.0;
  static const double tripRowMinHeight = 64.0;

  static bool useVerticalStack(BuildContext context) {
    final double width = MediaQuery.sizeOf(context).width;
    final double scaledBody = MediaQuery.textScalerOf(context).scale(14.0);
    return width < 330.0 || scaledBody >= 18.0;
  }
}

class AppTypography {
  AppTypography._();

  static const String uiFontFamily = 'Inter';
  static const String numericFontFamily = 'Manrope';

  static const List<FontFeature> tabularNumerals = <FontFeature>[
    FontFeature.tabularFigures(),
  ];

  static const TextStyle speedometerHero = TextStyle(
    fontFamily: numericFontFamily,
    fontWeight: FontWeight.w700,
    fontVariations: <FontVariation>[FontVariation('wght', 700)],
    fontSize: 64.0,
    height: 1.05,
    letterSpacing: -1.0,
    color: AppColors.text,
    fontFeatures: tabularNumerals,
  );

  static const TextStyle displayMedium = TextStyle(
    fontFamily: numericFontFamily,
    fontWeight: FontWeight.w500,
    fontVariations: <FontVariation>[FontVariation('wght', 500)],
    fontSize: 36.0,
    height: 40.0 / 36.0,
    color: AppColors.text,
    fontFeatures: tabularNumerals,
  );

  static const TextStyle headlineMedium = TextStyle(
    fontFamily: numericFontFamily,
    fontWeight: FontWeight.w600,
    fontVariations: <FontVariation>[FontVariation('wght', 600)],
    fontSize: 28.0,
    height: 34.0 / 28.0,
    color: AppColors.text,
    fontFeatures: tabularNumerals,
  );

  static const TextStyle numericMedium = TextStyle(
    fontFamily: numericFontFamily,
    fontWeight: FontWeight.w600,
    fontVariations: <FontVariation>[FontVariation('wght', 600)],
    fontSize: 18.0,
    height: 24.0 / 18.0,
    color: AppColors.text,
    fontFeatures: tabularNumerals,
  );

  static const TextStyle numericSmall = TextStyle(
    fontFamily: numericFontFamily,
    fontWeight: FontWeight.w500,
    fontVariations: <FontVariation>[FontVariation('wght', 500)],
    fontSize: 14.0,
    height: 20.0 / 14.0,
    color: AppColors.secondary,
    fontFeatures: tabularNumerals,
  );

  static const TextStyle titleLarge = TextStyle(
    fontFamily: uiFontFamily,
    fontWeight: FontWeight.w600,
    fontVariations: <FontVariation>[FontVariation('wght', 600)],
    fontSize: 22.0,
    height: 28.0 / 22.0,
    color: AppColors.text,
  );

  static const TextStyle titleMedium = TextStyle(
    fontFamily: uiFontFamily,
    fontWeight: FontWeight.w600,
    fontVariations: <FontVariation>[FontVariation('wght', 600)],
    fontSize: 15.0,
    height: 21.0 / 15.0,
    color: AppColors.text,
  );

  static const TextStyle bodyMedium = TextStyle(
    fontFamily: uiFontFamily,
    fontWeight: FontWeight.w400,
    fontVariations: <FontVariation>[FontVariation('wght', 400)],
    fontSize: 14.0,
    height: 20.0 / 14.0,
    color: AppColors.text,
  );

  static const TextStyle labelMedium = TextStyle(
    fontFamily: uiFontFamily,
    fontWeight: FontWeight.w500,
    fontVariations: <FontVariation>[FontVariation('wght', 500)],
    fontSize: 12.0,
    height: 16.0 / 12.0,
    color: AppColors.secondary,
  );

  static const TextStyle labelSmall = TextStyle(
    fontFamily: uiFontFamily,
    fontWeight: FontWeight.w400,
    fontVariations: <FontVariation>[FontVariation('wght', 400)],
    fontSize: 11.0,
    height: 16.0 / 11.0,
    color: AppColors.muted,
  );

  static const TextStyle wordmarkMoto = TextStyle(
    fontFamily: uiFontFamily,
    fontWeight: FontWeight.w700,
    fontVariations: <FontVariation>[FontVariation('wght', 700)],
    fontSize: 24.0,
    height: 1.15,
    letterSpacing: 1.5,
    color: AppColors.text,
  );

  static const TextStyle wordmarkOdo = TextStyle(
    fontFamily: numericFontFamily,
    fontWeight: FontWeight.w700,
    fontVariations: <FontVariation>[FontVariation('wght', 700)],
    fontSize: 24.0,
    height: 1.15,
    letterSpacing: 1.5,
    color: AppColors.active,
  );

  static TextTheme get textTheme => const TextTheme(
        displayLarge: speedometerHero,
        displayMedium: displayMedium,
        headlineMedium: headlineMedium,
        titleLarge: titleLarge,
        titleMedium: titleMedium,
        bodyMedium: bodyMedium,
        labelMedium: labelMedium,
        labelSmall: labelSmall,
      );
}

class AppDecorations {
  AppDecorations._();

  static BoxDecoration glassPanel({
    BorderRadius? borderRadius,
    Color? borderColor,
    Color? fillColor,
  }) {
    return BoxDecoration(
      color: fillColor ?? AppColors.glassSurface,
      borderRadius: borderRadius ?? AppRadius.panelBorder,
      border: Border.all(
        color: borderColor ?? AppColors.subtleBorder,
        width: 1.0,
      ),
    );
  }

  static BoxDecoration surfaceTile({
    BorderRadius? borderRadius,
    Color? borderColor,
    Color? fillColor,
  }) {
    return BoxDecoration(
      color: fillColor ?? AppColors.surface,
      borderRadius: borderRadius ?? AppRadius.tileBorder,
      border: Border.all(
        color: borderColor ?? AppColors.subtleBorder,
        width: 1.0,
      ),
    );
  }
}

class AppTheme {
  AppTheme._();

  static const SystemUiOverlayStyle overlayStyle = SystemUiOverlayStyle(
    statusBarColor: Colors.transparent,
    statusBarIconBrightness: Brightness.light,
    statusBarBrightness: Brightness.dark,
    systemNavigationBarColor: AppColors.background,
    systemNavigationBarIconBrightness: Brightness.light,
  );

  static ThemeData get darkTheme => buildTheme();

  static ThemeData buildTheme({bool highContrast = false}) {
    final Color borderColor = highContrast
        ? AppColors.alpha(AppColors.text, 0.24)
        : AppColors.subtleBorder;
    final Color surfaceColor = highContrast ? const Color(0xFF122021) : AppColors.surface;

    final ColorScheme scheme = ColorScheme(
      brightness: Brightness.dark,
      primary: AppColors.primary,
      onPrimary: AppColors.text,
      primaryContainer: AppColors.surface2,
      onPrimaryContainer: AppColors.active,
      secondary: AppColors.active,
      onSecondary: AppColors.background,
      secondaryContainer: AppColors.surface2,
      onSecondaryContainer: AppColors.secondary,
      tertiary: AppColors.accent,
      onTertiary: AppColors.background,
      error: AppColors.danger,
      onError: AppColors.text,
      surface: surfaceColor,
      onSurface: AppColors.text,
      onSurfaceVariant: AppColors.secondary,
      outline: borderColor,
      outlineVariant: AppColors.muted,
    );

    return ThemeData(
      useMaterial3: true,
      brightness: Brightness.dark,
      colorScheme: scheme,
      scaffoldBackgroundColor: AppColors.background,
      canvasColor: AppColors.background,
      fontFamily: AppTypography.uiFontFamily,
      textTheme: AppTypography.textTheme,
      splashFactory: InkSparkle.splashFactory,
      appBarTheme: const AppBarTheme(
        backgroundColor: Colors.transparent,
        foregroundColor: AppColors.text,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
        systemOverlayStyle: overlayStyle,
        titleTextStyle: AppTypography.titleLarge,
      ),
      dividerTheme: DividerThemeData(
        color: borderColor,
        thickness: 1.0,
        space: 1.0,
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          backgroundColor: AppColors.primary,
          foregroundColor: AppColors.text,
          minimumSize: const Size(AppSpacing.minTouchTarget, AppSpacing.minTouchTarget),
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.s20,
            vertical: AppSpacing.s12,
          ),
          shape: RoundedRectangleBorder(borderRadius: AppRadius.tileBorder),
          textStyle: AppTypography.titleMedium,
          elevation: 0,
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: AppColors.text,
          minimumSize: const Size(AppSpacing.minTouchTarget, AppSpacing.minTouchTarget),
          side: BorderSide(color: borderColor, width: 1.0),
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.s16,
            vertical: AppSpacing.s12,
          ),
          shape: RoundedRectangleBorder(borderRadius: AppRadius.tileBorder),
          textStyle: AppTypography.bodyMedium,
        ),
      ),
      switchTheme: SwitchThemeData(
        thumbColor: WidgetStateProperty.resolveWith((Set<WidgetState> states) {
          if (states.contains(WidgetState.selected)) {
            return AppColors.text;
          }
          return AppColors.muted;
        }),
        trackColor: WidgetStateProperty.resolveWith((Set<WidgetState> states) {
          if (states.contains(WidgetState.selected)) {
            return AppColors.active;
          }
          return AppColors.surface2;
        }),
        trackOutlineColor: WidgetStateProperty.all(Colors.transparent),
      ),
      sliderTheme: SliderThemeData(
        activeTrackColor: AppColors.active,
        inactiveTrackColor: AppColors.surface2,
        thumbColor: AppColors.active,
        overlayColor: AppColors.alpha(AppColors.active, 0.16),
        valueIndicatorColor: AppColors.primary,
        valueIndicatorTextStyle: AppTypography.labelMedium.copyWith(
          color: AppColors.text,
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: AppColors.surface2,
        hintStyle: AppTypography.bodyMedium.copyWith(color: AppColors.muted),
        labelStyle: AppTypography.labelMedium,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.s16,
          vertical: AppSpacing.s12,
        ),
        border: OutlineInputBorder(
          borderRadius: AppRadius.smallBorder,
          borderSide: BorderSide(color: borderColor),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: AppRadius.smallBorder,
          borderSide: BorderSide(color: borderColor),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: AppRadius.smallBorder,
          borderSide: const BorderSide(
            color: AppColors.active,
            width: AppSpacing.strokeWidth,
          ),
        ),
      ),
      snackBarTheme: SnackBarThemeData(
        backgroundColor: AppColors.surface2,
        contentTextStyle: AppTypography.bodyMedium,
        shape: RoundedRectangleBorder(borderRadius: AppRadius.tileBorder),
        behavior: SnackBarBehavior.floating,
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: surfaceColor,
        surfaceTintColor: Colors.transparent,
        modalBackgroundColor: surfaceColor,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(
            top: Radius.circular(AppRadius.panel),
          ),
        ),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: surfaceColor,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: AppRadius.panelBorder,
          side: BorderSide(color: borderColor),
        ),
        titleTextStyle: AppTypography.titleLarge,
        contentTextStyle: AppTypography.bodyMedium,
      ),
    );
  }
}
