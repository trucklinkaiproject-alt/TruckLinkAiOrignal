import 'package:flutter/material.dart';
import 'package:trucklinkai_orignal/Core/Theme/hciTokens.dart';

class AppTheme {
  static ThemeData get authTheme => _buildTheme(HciModulePalette.auth());

  static ThemeData get lightTheme => shipperLightTheme;
  static ThemeData get darkTheme => shipperDarkTheme;

  static ThemeData get shipperLightTheme =>
      _buildTheme(HciModulePalette.shipperLight());
  static ThemeData get shipperDarkTheme =>
      _buildTheme(HciModulePalette.shipperDark());

  static ThemeData get brokerLightTheme =>
      _buildTheme(HciModulePalette.brokerLight());
  static ThemeData get brokerDarkTheme =>
      _buildTheme(HciModulePalette.brokerDark());

  static ThemeData get driverLightTheme =>
      _buildTheme(HciModulePalette.driverLight());
  static ThemeData get driverDarkTheme =>
      _buildTheme(HciModulePalette.driverDark());

  /// Returns a subtly distinct nested container surface for Light & Dark themes.
  static Color nestedSurface(BuildContext context) =>
      HciModulePalette.of(context).nestedSurface;

  /// Returns an input field fill color with visible contrast against cards & scaffolds.
  static Color inputSurface(BuildContext context) =>
      HciModulePalette.of(context).inputSurface;

  static ThemeData _buildTheme(HciModulePalette p) {
    final brightness = p.isDark ? Brightness.dark : Brightness.light;
    final baseText = p.isDark
        ? ThemeData.dark().textTheme
        : ThemeData.light().textTheme;

    final colorScheme = ColorScheme(
      brightness: brightness,
      primary: p.primaryAction,
      onPrimary: Colors.white,
      secondary: HciBrand.indigo,
      onSecondary: Colors.white,
      tertiary: HciBrand.mint,
      onTertiary: Colors.white,
      error: HciBrand.coral,
      onError: Colors.white,
      surface: p.surface,
      onSurface: p.textPrimary,
      onSurfaceVariant: p.textSecondary,
      surfaceContainerHighest: p.nestedSurface,
      outline: p.borderStrong,
      outlineVariant: p.border,
    );

    TextStyle displayStyle(TextStyle? s, FontWeight w) => (s ?? const TextStyle())
        .copyWith(
          fontFamily: HciBrand.displayFont,
          fontFamilyFallback: const ['Poppins'],
          fontWeight: w,
          color: p.textPrimary,
          letterSpacing: -0.25,
        );

    TextStyle bodyStyle(TextStyle? s, {Color? color}) => (s ?? const TextStyle())
        .copyWith(
          fontFamily: HciBrand.bodyFont,
          fontFamilyFallback: const ['Poppins'],
          color: color ?? p.textPrimary,
        );

    final textTheme = baseText.copyWith(
      displayLarge: displayStyle(baseText.displayLarge, FontWeight.w800),
      displayMedium: displayStyle(baseText.displayMedium, FontWeight.w800),
      displaySmall: displayStyle(baseText.displaySmall, FontWeight.w700),
      headlineLarge: displayStyle(baseText.headlineLarge, FontWeight.w700),
      headlineMedium: displayStyle(baseText.headlineMedium, FontWeight.w700),
      headlineSmall: displayStyle(baseText.headlineSmall, FontWeight.w700),
      titleLarge: displayStyle(baseText.titleLarge, FontWeight.w700),
      titleMedium: displayStyle(baseText.titleMedium, FontWeight.w600),
      titleSmall: displayStyle(baseText.titleSmall, FontWeight.w600),
      bodyLarge: bodyStyle(baseText.bodyLarge),
      bodyMedium: bodyStyle(baseText.bodyMedium),
      bodySmall: bodyStyle(baseText.bodySmall, color: p.textSecondary),
      labelLarge: displayStyle(baseText.labelLarge, FontWeight.w700),
      labelMedium: bodyStyle(baseText.labelMedium, color: p.textSecondary),
      labelSmall: bodyStyle(baseText.labelSmall, color: p.textMuted),
    );

    return ThemeData(
      useMaterial3: true,
      brightness: brightness,
      fontFamily: HciBrand.bodyFont,
      fontFamilyFallback: const ['Poppins'],
      extensions: [p],
      colorScheme: colorScheme,
      scaffoldBackgroundColor: p.canvasBase,
      cardColor: p.surface,
      canvasColor: p.surface,
      dividerColor: p.border,
      iconTheme: IconThemeData(color: p.textPrimary),
      textTheme: textTheme,
      cardTheme: CardThemeData(
        color: p.surface,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: BorderSide(color: p.border, width: 1),
        ),
      ),
      dividerTheme: DividerThemeData(color: p.border, thickness: 1),
      listTileTheme: ListTileThemeData(
        textColor: p.textPrimary,
        iconColor: p.textSecondary,
      ),
      popupMenuTheme: PopupMenuThemeData(
        color: p.surface,
        surfaceTintColor: Colors.transparent,
        textStyle: TextStyle(color: p.textPrimary),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: BorderSide(color: p.border),
        ),
      ),
      dropdownMenuTheme: DropdownMenuThemeData(
        menuStyle: MenuStyle(
          backgroundColor: WidgetStatePropertyAll(p.surface),
        ),
      ),
      appBarTheme: AppBarTheme(
        backgroundColor: p.statusBarBg,
        foregroundColor: Colors.white,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        iconTheme: const IconThemeData(color: Colors.white),
        titleTextStyle: const TextStyle(
          fontFamily: HciBrand.displayFont,
          fontFamilyFallback: ['Poppins'],
          fontSize: 17,
          fontWeight: FontWeight.w700,
          color: Colors.white,
          letterSpacing: -0.2,
        ),
      ),
      bottomNavigationBarTheme: BottomNavigationBarThemeData(
        backgroundColor: p.navSurface,
        selectedItemColor: p.accent,
        unselectedItemColor: p.textMuted,
        elevation: 0,
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: p.surface,
        surfaceTintColor: Colors.transparent,
        titleTextStyle: TextStyle(
          color: p.textPrimary,
          fontSize: 17,
          fontWeight: FontWeight.w700,
          fontFamily: HciBrand.displayFont,
          fontFamilyFallback: const ['Poppins'],
        ),
        contentTextStyle: TextStyle(
          color: p.textSecondary,
          fontSize: 13.5,
          fontFamily: HciBrand.bodyFont,
          fontFamilyFallback: const ['Poppins'],
        ),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(18),
          side: BorderSide(color: p.border),
        ),
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: p.surface,
        surfaceTintColor: Colors.transparent,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
        ),
      ),
      tabBarTheme: TabBarThemeData(
        labelColor: p.textPrimary,
        unselectedLabelColor: p.textMuted,
        dividerColor: p.border,
      ),
      snackBarTheme: SnackBarThemeData(
        backgroundColor: p.isDark ? p.nestedSurface : HciBrand.navy,
        contentTextStyle: const TextStyle(
          color: Colors.white,
          fontFamily: HciBrand.bodyFont,
          fontWeight: FontWeight.w500,
        ),
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: p.inputSurface,
        labelStyle: TextStyle(
          color: p.textSecondary,
          fontSize: 13,
          fontWeight: FontWeight.w500,
        ),
        hintStyle: TextStyle(color: p.textMuted, fontSize: 13),
        contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(color: p.borderStrong, width: 1.4),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(color: p.borderStrong, width: 1.4),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(color: p.primaryAction, width: 1.8),
        ),
        errorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: HciBrand.coral, width: 1.4),
        ),
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          backgroundColor: p.primaryAction,
          foregroundColor: Colors.white,
          elevation: 0,
          minimumSize: const Size(0, 48),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
          textStyle: const TextStyle(
            fontFamily: HciBrand.displayFont,
            fontFamilyFallback: ['Poppins'],
            fontSize: 14,
            fontWeight: FontWeight.w700,
          ),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: p.textPrimary,
          backgroundColor: p.surface,
          minimumSize: const Size(0, 46),
          side: BorderSide(color: p.borderStrong, width: 1.4),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
          textStyle: const TextStyle(
            fontFamily: HciBrand.displayFont,
            fontFamilyFallback: ['Poppins'],
            fontSize: 13.5,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
    );
  }
}
