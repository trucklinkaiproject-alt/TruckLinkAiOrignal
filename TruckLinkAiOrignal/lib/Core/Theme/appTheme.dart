import 'package:flutter/material.dart';
import 'package:trucklinkai_orignal/Core/Constants/appColors.dart';

class AppTheme {
  static ThemeData get lightTheme {
    const colorScheme = ColorScheme.light(
      primary: Appcolors.primaryBlue,
      secondary: Appcolors.secondaryPurple,
      tertiary: Appcolors.tertiaryGreen,
      surface: Colors.white,
      onSurface: Color(0xFF1E293B),
      onSurfaceVariant: Color(0xFF64748B),
      outlineVariant: Color(0xFFE2E8F0),
    );

    return ThemeData(
      useMaterial3: true,
      brightness: Brightness.light,
      fontFamily: 'Poppins',
      colorScheme: colorScheme,
      scaffoldBackgroundColor: const Color(0xFFF5F6FA),
      cardColor: Colors.white,
      dividerColor: const Color(0xFFE2E8F0),
      appBarTheme: const AppBarTheme(
        backgroundColor: Colors.white,
        foregroundColor: Color(0xFF1E293B),
        surfaceTintColor: Colors.white,
        elevation: 0.5,
      ),
      bottomNavigationBarTheme: const BottomNavigationBarThemeData(
        backgroundColor: Colors.white,
        selectedItemColor: Appcolors.primaryBlue,
        unselectedItemColor: Color(0xFF475569),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: Colors.white,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
      ),
      bottomSheetTheme: const BottomSheetThemeData(
        backgroundColor: Colors.white,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: Colors.white,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: BorderSide.none,
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: BorderSide(color: Colors.grey.withValues(alpha: 0.18)),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: const BorderSide(color: Appcolors.primaryBlue, width: 1.6),
        ),
      ),
    );
  }

  /// Returns a subtly distinct nested container surface for both Light and Dark themes.
  static Color nestedSurface(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return isDark ? const Color(0xFF263449) : const Color(0xFFF5F6FA);
  }

  /// Returns an input field fill color with visible contrast against cards & scaffolds.
  static Color inputSurface(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return isDark ? const Color(0xFF162032) : Colors.white;
  }

  static ThemeData get darkTheme {
    const surfaceDark = Color(0xFF1E293B);
    const scaffoldDark = Color(0xFF0F172A);
    const nestedDark = Color(0xFF263449);
    const inputDark = Color(0xFF162032);
    const borderDark = Color(0xFF334155);
    const primaryText = Color(0xFFF1F5F9);
    const secondaryText = Color(0xFF94A3B8);

    const colorScheme = ColorScheme.dark(
      primary: Appcolors.primaryBlue,
      secondary: Appcolors.secondaryPurple,
      tertiary: Appcolors.tertiaryGreen,
      surface: surfaceDark,
      surfaceContainerHighest: nestedDark,
      onSurface: primaryText,
      onSurfaceVariant: secondaryText,
      outline: borderDark,
      outlineVariant: borderDark,
    );

    return ThemeData(
      useMaterial3: true,
      brightness: Brightness.dark,
      fontFamily: 'Poppins',
      colorScheme: colorScheme,
      scaffoldBackgroundColor: scaffoldDark,
      cardColor: surfaceDark,
      canvasColor: surfaceDark,
      dividerColor: borderDark,
      iconTheme: const IconThemeData(color: primaryText),
      cardTheme: CardThemeData(
        color: surfaceDark,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      ),
      dividerTheme: const DividerThemeData(
        color: borderDark,
        thickness: 1,
      ),
      textTheme: ThemeData.dark().textTheme.apply(
            fontFamily: 'Poppins',
            bodyColor: primaryText,
            displayColor: primaryText,
          ),
      listTileTheme: const ListTileThemeData(
        textColor: primaryText,
        iconColor: secondaryText,
      ),
      popupMenuTheme: const PopupMenuThemeData(
        color: surfaceDark,
        surfaceTintColor: Colors.transparent,
        textStyle: TextStyle(color: primaryText),
      ),
      dropdownMenuTheme: const DropdownMenuThemeData(
        menuStyle: MenuStyle(
          backgroundColor: WidgetStatePropertyAll(surfaceDark),
        ),
      ),
      appBarTheme: const AppBarTheme(
        backgroundColor: surfaceDark,
        foregroundColor: primaryText,
        surfaceTintColor: Colors.transparent,
        elevation: 0.5,
      ),
      bottomNavigationBarTheme: const BottomNavigationBarThemeData(
        backgroundColor: surfaceDark,
        selectedItemColor: Appcolors.primaryBlue,
        unselectedItemColor: secondaryText,
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: surfaceDark,
        surfaceTintColor: Colors.transparent,
        titleTextStyle: const TextStyle(
          color: primaryText,
          fontSize: 18,
          fontWeight: FontWeight.w700,
          fontFamily: 'Poppins',
        ),
        contentTextStyle: const TextStyle(
          color: secondaryText,
          fontSize: 14,
          fontFamily: 'Poppins',
        ),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
      ),
      bottomSheetTheme: const BottomSheetThemeData(
        backgroundColor: surfaceDark,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
        ),
      ),
      tabBarTheme: const TabBarThemeData(
        labelColor: primaryText,
        unselectedLabelColor: secondaryText,
        dividerColor: borderDark,
      ),
      snackBarTheme: const SnackBarThemeData(
        backgroundColor: nestedDark,
        contentTextStyle: TextStyle(color: primaryText),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: inputDark,
        labelStyle: const TextStyle(color: secondaryText),
        hintStyle: const TextStyle(color: Color(0xFF64748B)),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: const BorderSide(color: borderDark),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: const BorderSide(color: borderDark),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: const BorderSide(color: Appcolors.primaryBlue, width: 1.6),
        ),
      ),
    );
  }
}

