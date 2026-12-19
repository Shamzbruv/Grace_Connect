import 'app_motion.dart';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'app_colors.dart';
import 'package:flutter/services.dart';
import 'app_typography.dart';

class AppTheme {
  // Premium Layout Constants
  static const double radiusCard = 16.0;
  static const double radiusButton = 12.0;
  static const double radiusInput = 12.0;

  static ThemeData get lightTheme {
    final colorScheme = ColorScheme.fromSeed(
      seedColor: AppColors.primary,
      brightness: Brightness.light,
    ).copyWith(
      primary: AppColors.primary, // Deep Navy
      onPrimary: Colors.white,
      secondary: AppColors.warmInk,
      onSecondary: Colors.white,
      secondaryContainer: AppColors.paleGold,
      onSecondaryContainer: const Color(0xFF291800),
      primaryContainer: AppColors.warmSurface,
      onPrimaryContainer: AppColors.primary,
      outlineVariant: AppColors.warmBorder,
      onSurfaceVariant: AppColors.textSecondary,
      tertiary: AppColors.tertiary,
      surface: AppColors.surface,
      onSurface: AppColors.textPrimary,
      error: AppColors.error,
    );

    return _buildTheme(colorScheme);
  }

  static ThemeData get darkTheme {
    final colorScheme = ColorScheme.fromSeed(
      seedColor: AppColors.primary,
      brightness: Brightness.dark,
    ).copyWith(
      primary: const Color(0xFFEAD2A5),
      onPrimary: AppColors.primary,
      secondary: const Color(0xFFE4BD7F),
      onSecondary: AppColors.primary,
      secondaryContainer: const Color(0xFF43362A),
      onSecondaryContainer: const Color(0xFFF0D3A1),
      outlineVariant: AppColors.darkBorder,
      onSurfaceVariant: const Color(0xFFC0C4CD),
      tertiary: AppColors.tertiary,
      surface: AppColors.surfaceDark, // Deep Charcoal/Navy
      onSurface: AppColors.textPrimaryDark,
      error: const Color(0xFFFFB4AB),
      onError: const Color(0xFF690005),
    );

    return _buildTheme(colorScheme);
  }

  static ThemeData _buildTheme(ColorScheme colorScheme) {
    final isDark = colorScheme.brightness == Brightness.dark;

    return ThemeData(
      pageTransitionsTheme: const PageTransitionsTheme(builders: {
        TargetPlatform.android:
            GraceTransitions(PredictiveBackPageTransitionsBuilder()),
        TargetPlatform.iOS: GraceTransitions(CupertinoPageTransitionsBuilder()),
        TargetPlatform.macOS:
            GraceTransitions(CupertinoPageTransitionsBuilder()),
        TargetPlatform.windows:
            GraceTransitions(FadeForwardsPageTransitionsBuilder()),
        TargetPlatform.linux:
            GraceTransitions(FadeForwardsPageTransitionsBuilder()),
        TargetPlatform.fuchsia:
            GraceTransitions(FadeForwardsPageTransitionsBuilder()),
      }),
      useMaterial3: true,
      colorScheme: colorScheme,
      scaffoldBackgroundColor:
          isDark ? AppColors.backgroundDark : AppColors.background,
      fontFamily: GoogleFonts.outfit().fontFamily,
      textTheme:
          isDark ? AppTypography.darkTextTheme : AppTypography.lightTextTheme,
      appBarTheme: AppBarTheme(
        foregroundColor: colorScheme.onSurface,
        scrolledUnderElevation: 0,
        surfaceTintColor: Colors.transparent,
        systemOverlayStyle:
            (isDark ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark)
                .copyWith(
                    statusBarColor: Colors.transparent,
                    systemNavigationBarColor: colorScheme.surface,
                    systemNavigationBarIconBrightness:
                        isDark ? Brightness.light : Brightness.dark),
        backgroundColor:
            isDark ? AppColors.backgroundDark : AppColors.background,
        elevation: 0,
        centerTitle: true,
      ),
      expansionTileTheme: ExpansionTileThemeData(
          iconColor: colorScheme.secondary,
          collapsedIconColor: colorScheme.onSurfaceVariant,
          textColor: colorScheme.onSurface,
          shape: const Border(),
          collapsedShape: const Border()),
      popupMenuTheme: PopupMenuThemeData(
          color: colorScheme.surface,
          elevation: 3,
          surfaceTintColor: Colors.transparent,
          shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(radiusCard),
              side: BorderSide(color: colorScheme.outlineVariant))),
      progressIndicatorTheme:
          ProgressIndicatorThemeData(color: colorScheme.secondary),
      textButtonTheme: TextButtonThemeData(
          style: TextButton.styleFrom(minimumSize: const Size(48, 48))),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          backgroundColor: colorScheme.primary,
          foregroundColor: colorScheme.onPrimary,
          elevation: 0,
          shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(radiusButton)),
          padding: const EdgeInsets.symmetric(vertical: 16, horizontal: 24),
          textStyle:
              GoogleFonts.outfit(fontSize: 16, fontWeight: FontWeight.bold),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          minimumSize: const Size(0, 50),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(radiusButton),
          ),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          minimumSize: const Size(0, 48),
          side: BorderSide(color: colorScheme.outlineVariant),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(radiusButton),
          ),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: isDark ? AppColors.surfaceDark : AppColors.surface,
        contentPadding:
            const EdgeInsets.symmetric(horizontal: 16, vertical: 15),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(radiusInput),
          borderSide: BorderSide.none,
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(radiusInput),
          borderSide: BorderSide(color: colorScheme.outlineVariant, width: 1),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(radiusInput),
          borderSide: BorderSide(color: colorScheme.primary, width: 2),
        ),
        errorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(radiusInput),
          borderSide: BorderSide(color: colorScheme.error),
        ),
        focusedErrorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(radiusInput),
          borderSide: BorderSide(color: colorScheme.error, width: 2),
        ),
        hintStyle: TextStyle(color: colorScheme.onSurfaceVariant),
      ),
      cardTheme: CardThemeData(
        color: colorScheme.surface,
        elevation: 0,
        surfaceTintColor: Colors.transparent,
        margin: const EdgeInsets.symmetric(vertical: 8),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(radiusCard),
          side: BorderSide(color: colorScheme.outlineVariant),
        ),
        clipBehavior: Clip.antiAlias,
      ),
      listTileTheme: ListTileThemeData(
        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(radiusCard)),
        iconColor: colorScheme.onSurfaceVariant,
        textColor: colorScheme.onSurface,
      ),
      iconTheme: IconThemeData(color: colorScheme.onSurface),
      dividerTheme:
          DividerThemeData(color: colorScheme.outlineVariant, thickness: 1),
      sliderTheme: SliderThemeData(
        activeTrackColor: colorScheme.primary,
        inactiveTrackColor: colorScheme.onSurface.withValues(alpha: 0.22),
        thumbColor: colorScheme.primary,
        overlayColor: colorScheme.primary.withValues(alpha: 0.16),
        valueIndicatorColor: colorScheme.primary,
        valueIndicatorTextStyle: GoogleFonts.outfit(
          color: colorScheme.onPrimary,
          fontWeight: FontWeight.w700,
        ),
      ),
      drawerTheme: DrawerThemeData(
        backgroundColor: isDark ? AppColors.surfaceDark : AppColors.background,
      ),
      bottomSheetTheme: BottomSheetThemeData(
        constraints: const BoxConstraints(maxWidth: 640),
        surfaceTintColor: Colors.transparent,
        dragHandleColor: colorScheme.outline,
        clipBehavior: Clip.antiAlias,
        backgroundColor: isDark ? AppColors.surfaceDark : AppColors.surface,
        modalBackgroundColor:
            isDark ? AppColors.surfaceDark : AppColors.surface,
        shape: const RoundedRectangleBorder(
            borderRadius: BorderRadius.vertical(top: Radius.circular(28))),
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor:
            isDark ? AppColors.surfaceDark : AppColors.primaryVariant,
        contentTextStyle: GoogleFonts.outfit(
          color: Colors.white,
          fontSize: 15,
          fontWeight: FontWeight.w600,
        ),
        actionTextColor: AppColors.goldHighlight,
        elevation: 3,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(18),
          side: BorderSide(
            color: isDark ? Colors.white12 : Colors.black12,
          ),
        ),
        insetPadding: const EdgeInsets.fromLTRB(18, 0, 18, 18),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: isDark ? AppColors.surfaceDark : AppColors.surface,
        surfaceTintColor: Colors.transparent,
        elevation: 4,
        titleTextStyle: GoogleFonts.outfit(
          color: colorScheme.onSurface,
          fontSize: 22,
          fontWeight: FontWeight.w800,
        ),
        contentTextStyle: GoogleFonts.outfit(
          color: colorScheme.onSurfaceVariant,
          fontSize: 15,
          height: 1.35,
        ),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(24),
          side: BorderSide(
            color: isDark ? Colors.white10 : const Color(0xFFE5E7EB),
          ),
        ),
      ),
    );
  }
}
