import 'package:flutter/material.dart';

enum TruckLinkModule { auth, shipper, broker, driver }

/// Core brand & semantic palette matching the TruckLink AI HCI Redesign Studio.
class HciBrand {
  HciBrand._();

  static const Color navy = Color(0xFF0D2342);
  static const Color navy2 = Color(0xFF1B4275);
  static const Color blue = Color(0xFF2563EB);
  static const Color blueHover = Color(0xFF1D4ED8);
  static const Color blueSoft = Color(0xFFEAF2FF);
  static const Color mint = Color(0xFF0D9488);
  static const Color mintDark = Color(0xFF0F766E);
  static const Color mintSoft = Color(0xFFE6F7F4);
  static const Color indigo = Color(0xFF4F46E5);
  static const Color indigoDark = Color(0xFF3730A3);
  static const Color indigoSoft = Color(0xFFEEF2FF);
  static const Color amber = Color(0xFFD97706);
  static const Color amberSoft = Color(0xFFFFF5E1);
  static const Color coral = Color(0xFFDC2626);
  static const Color coralSoft = Color(0xFFFFF0F0);
  static const Color cyan = Color(0xFF38BDF8);

  static const String displayFont = 'PlusJakartaSans';
  static const String bodyFont = 'DMSans';
}

/// Complete Light & Dark visual tokens per TruckLink AI role module.
@immutable
class HciModulePalette extends ThemeExtension<HciModulePalette> {
  final TruckLinkModule module;
  final bool isDark;
  final Color canvasBase;
  final List<Color> canvasGradient;
  final Color canvasGlowTop;
  final Color canvasGlowBottom;
  final LinearGradient headerGradient;
  final Color statusBarBg;
  final LinearGradient heroGradient;
  final Color heroGlowTop;
  final Color heroGlowBottom;
  final LinearGradient primaryButtonGradient;
  final Color primaryAction;
  final Color surface;
  final Color surfaceAlt;
  final Color nestedSurface;
  final Color inputSurface;
  final Color navSurface;
  final Color border;
  final Color borderStrong;
  final Color chip;
  final Color accent;
  final Color accentSoft;
  final Color textPrimary;
  final Color textSecondary;
  final Color textMuted;
  final Color shadowColor;
  final Color aiCardBorder;
  final List<Color> aiCardGradient;

  const HciModulePalette({
    required this.module,
    required this.isDark,
    required this.canvasBase,
    required this.canvasGradient,
    required this.canvasGlowTop,
    required this.canvasGlowBottom,
    required this.headerGradient,
    required this.statusBarBg,
    required this.heroGradient,
    required this.heroGlowTop,
    required this.heroGlowBottom,
    required this.primaryButtonGradient,
    required this.primaryAction,
    required this.surface,
    required this.surfaceAlt,
    required this.nestedSurface,
    required this.inputSurface,
    required this.navSurface,
    required this.border,
    required this.borderStrong,
    required this.chip,
    required this.accent,
    required this.accentSoft,
    required this.textPrimary,
    required this.textSecondary,
    required this.textMuted,
    required this.shadowColor,
    required this.aiCardBorder,
    required this.aiCardGradient,
  });

  static HciModulePalette of(BuildContext context) {
    final ext = Theme.of(context).extension<HciModulePalette>();
    if (ext != null) return ext;
    return Theme.of(context).brightness == Brightness.dark
        ? HciModulePalette.shipperDark()
        : HciModulePalette.shipperLight();
  }

  // ── Shared Light/Dark neutral helpers ──
  static const _lightText1 = Color(0xFF0B192C);
  static const _lightText2 = Color(0xFF42546C);
  static const _lightText3 = Color(0xFF697A92);

  static const _darkCanvasBase = Color(0xFF0A1222);
  static const _darkSurface = Color(0xFF121E33);
  static const _darkSurfaceAlt = Color(0xFF182742);
  static const _darkNested = Color(0xFF1C2C49);
  static const _darkInput = Color(0xFF152238);
  static const _darkNav = Color(0xFF0F1A2E);
  static const _darkBorder = Color(0xFF23334F);
  static const _darkBorderStrong = Color(0xFF32476B);
  static const _darkChip = Color(0xFF1C2C49);
  static const _darkText1 = Color(0xFFF1F5F9);
  static const _darkText2 = Color(0xFFCBD5E1);
  static const _darkText3 = Color(0xFF94A3B8);

  factory HciModulePalette.auth() {
    return const HciModulePalette(
      module: TruckLinkModule.auth,
      isDark: false,
      canvasBase: Color(0xFFE6F0FF),
      canvasGradient: [Color(0xFFCFE2FF), Color(0xFFE6F0FF), Color(0xFFEAF4F7)],
      canvasGlowTop: Color(0x332563EB),
      canvasGlowBottom: Color(0x2E0D9488),
      headerGradient: LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [Color(0xFF0D2342), Color(0xFF1E5796)],
      ),
      statusBarBg: Color(0xFF0D2342),
      heroGradient: LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [Color(0xFF0D2342), Color(0xFF153A6E), Color(0xFF1D4E89)],
      ),
      heroGlowTop: Color(0x4738BDF8),
      heroGlowBottom: Color(0x3D14B8A6),
      primaryButtonGradient: LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [Color(0xFF2563EB), Color(0xFF1D4ED8)],
      ),
      primaryAction: Color(0xFF2563EB),
      surface: Color(0xFFF5F8FD),
      surfaceAlt: Color(0xFFEDF4FE),
      nestedSurface: Color(0xFFE7F0FC),
      inputSurface: Color(0xFFFFFFFF),
      navSurface: Color(0xFFFAFCFF),
      border: Color(0xFFCFE0F6),
      borderStrong: Color(0xFFB4CBEB),
      chip: Color(0xFFE1ECFB),
      accent: Color(0xFF1D4ED8),
      accentSoft: Color(0xFFDCEBFF),
      textPrimary: _lightText1,
      textSecondary: _lightText2,
      textMuted: _lightText3,
      shadowColor: Color(0x140D2342),
      aiCardBorder: Color(0xFF3B82F6),
      aiCardGradient: [Color(0xFFEEF2FF), Color(0xFFF5F9FF), Color(0xFFFFFFFF)],
    );
  }

  factory HciModulePalette.shipperLight() {
    return const HciModulePalette(
      module: TruckLinkModule.shipper,
      isDark: false,
      canvasBase: Color(0xFFE7F1FF),
      canvasGradient: [
        Color(0xFFCFE3FF),
        Color(0xFFE7F1FF),
        Color(0xFFF2F7FD),
        Color(0xFFE1F3F0),
      ],
      canvasGlowTop: Color(0x333B82F6),
      canvasGlowBottom: Color(0x2914B8A6),
      headerGradient: LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [Color(0xFF0D2342), Color(0xFF1D5696)],
      ),
      statusBarBg: Color(0xFF0D2342),
      heroGradient: LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [Color(0xFF0D2342), Color(0xFF16396B), Color(0xFF1E4B87)],
      ),
      heroGlowTop: Color(0x5260A5FA),
      heroGlowBottom: Color(0x4214B8A6),
      primaryButtonGradient: LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [Color(0xFF2563EB), Color(0xFF1D4ED8)],
      ),
      primaryAction: Color(0xFF2563EB),
      surface: Color(0xFFFCFDFF),
      surfaceAlt: Color(0xFFEDF4FF),
      nestedSurface: Color(0xFFEAF2FC),
      inputSurface: Color(0xFFFFFFFF),
      navSurface: Color(0xFFFCFEFF),
      border: Color(0xFFD1E1F8),
      borderStrong: Color(0xFFB6CCF0),
      chip: Color(0xFFE1ECFC),
      accent: Color(0xFF1D4ED8),
      accentSoft: Color(0xFFDCEBFF),
      textPrimary: _lightText1,
      textSecondary: _lightText2,
      textMuted: _lightText3,
      shadowColor: Color(0x140D2342),
      aiCardBorder: Color(0xFF3B82F6),
      aiCardGradient: [Color(0xFFEEF2FF), Color(0xFFF5F9FF), Color(0xFFFFFFFF)],
    );
  }

  factory HciModulePalette.shipperDark() {
    return const HciModulePalette(
      module: TruckLinkModule.shipper,
      isDark: true,
      canvasBase: _darkCanvasBase,
      canvasGradient: [Color(0xFF0D1E38), Color(0xFF0B1528), Color(0xFF091321)],
      canvasGlowTop: Color(0x383B82F6),
      canvasGlowBottom: Color(0x2614B8A6),
      headerGradient: LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [Color(0xFF09172B), Color(0xFF163C6B)],
      ),
      statusBarBg: Color(0xFF09172B),
      heroGradient: LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [Color(0xFF0D2342), Color(0xFF16396B), Color(0xFF1E4B87)],
      ),
      heroGlowTop: Color(0x5260A5FA),
      heroGlowBottom: Color(0x4214B8A6),
      primaryButtonGradient: LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [Color(0xFF2563EB), Color(0xFF1D4ED8)],
      ),
      primaryAction: Color(0xFF3B82F6),
      surface: _darkSurface,
      surfaceAlt: _darkSurfaceAlt,
      nestedSurface: _darkNested,
      inputSurface: _darkInput,
      navSurface: _darkNav,
      border: _darkBorder,
      borderStrong: _darkBorderStrong,
      chip: _darkChip,
      accent: Color(0xFF7AB0FF),
      accentSoft: Color(0x383B82F6),
      textPrimary: _darkText1,
      textSecondary: _darkText2,
      textMuted: _darkText3,
      shadowColor: Color(0x55000000),
      aiCardBorder: Color(0xFF60A5FA),
      aiCardGradient: [Color(0xFF162447), Color(0xFF12203A), Color(0xFF101B30)],
    );
  }

  factory HciModulePalette.brokerLight() {
    return const HciModulePalette(
      module: TruckLinkModule.broker,
      isDark: false,
      canvasBase: Color(0xFFEAEEFC),
      canvasGradient: [
        Color(0xFFD8E2F9),
        Color(0xFFEAEEFC),
        Color(0xFFF1F5FC),
        Color(0xFFE6ECF8),
      ],
      canvasGlowTop: Color(0x336366F1),
      canvasGlowBottom: Color(0x242563EB),
      headerGradient: LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [Color(0xFF102042), Color(0xFF31468E)],
      ),
      statusBarBg: Color(0xFF102042),
      heroGradient: LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [Color(0xFF102042), Color(0xFF243673), Color(0xFF374999)],
      ),
      heroGlowTop: Color(0x57818CF8),
      heroGlowBottom: Color(0x3D3B82F6),
      primaryButtonGradient: LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [Color(0xFF4F46E5), Color(0xFF3730A3)],
      ),
      primaryAction: Color(0xFF4F46E5),
      surface: Color(0xFFFCFDFF),
      surfaceAlt: Color(0xFFEFF2FD),
      nestedSurface: Color(0xFFE9EEFB),
      inputSurface: Color(0xFFFFFFFF),
      navSurface: Color(0xFFFCFDFF),
      border: Color(0xFFD4DCF5),
      borderStrong: Color(0xFFB8C5EA),
      chip: Color(0xFFE4E9FA),
      accent: Color(0xFF4338CA),
      accentSoft: Color(0xFFE0E7FF),
      textPrimary: _lightText1,
      textSecondary: _lightText2,
      textMuted: _lightText3,
      shadowColor: Color(0x140D2342),
      aiCardBorder: Color(0xFF4F46E5),
      aiCardGradient: [Color(0xFFEEF2FF), Color(0xFFF5F7FF), Color(0xFFFFFFFF)],
    );
  }

  factory HciModulePalette.brokerDark() {
    return const HciModulePalette(
      module: TruckLinkModule.broker,
      isDark: true,
      canvasBase: Color(0xFF090F21),
      canvasGradient: [Color(0xFF121A3B), Color(0xFF0C1329), Color(0xFF090F21)],
      canvasGlowTop: Color(0x3D6366F1),
      canvasGlowBottom: Color(0x243B82F6),
      headerGradient: LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [Color(0xFF0C1530), Color(0xFF273773)],
      ),
      statusBarBg: Color(0xFF0C1530),
      heroGradient: LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [Color(0xFF102042), Color(0xFF243673), Color(0xFF374999)],
      ),
      heroGlowTop: Color(0x57818CF8),
      heroGlowBottom: Color(0x3D3B82F6),
      primaryButtonGradient: LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [Color(0xFF4F46E5), Color(0xFF3730A3)],
      ),
      primaryAction: Color(0xFF6366F1),
      surface: _darkSurface,
      surfaceAlt: _darkSurfaceAlt,
      nestedSurface: _darkNested,
      inputSurface: _darkInput,
      navSurface: _darkNav,
      border: _darkBorder,
      borderStrong: _darkBorderStrong,
      chip: _darkChip,
      accent: Color(0xFFA5B4FC),
      accentSoft: Color(0x474F46E5),
      textPrimary: _darkText1,
      textSecondary: _darkText2,
      textMuted: _darkText3,
      shadowColor: Color(0x55000000),
      aiCardBorder: Color(0xFF818CF8),
      aiCardGradient: [Color(0xFF1A224B), Color(0xFF141D3D), Color(0xFF101830)],
    );
  }

  factory HciModulePalette.driverLight() {
    return const HciModulePalette(
      module: TruckLinkModule.driver,
      isDark: false,
      canvasBase: Color(0xFFE3F6F2),
      canvasGradient: [
        Color(0xFFC9EFE8),
        Color(0xFFE3F6F2),
        Color(0xFFEEF6FB),
        Color(0xFFDDECF9),
      ],
      canvasGlowTop: Color(0x3814B8A6),
      canvasGlowBottom: Color(0x2938BDF8),
      headerGradient: LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [Color(0xFF0B3A3D), Color(0xFF117A75)],
      ),
      statusBarBg: Color(0xFF0B3A3D),
      heroGradient: LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [Color(0xFF0B3A3D), Color(0xFF0F5E5B), Color(0xFF0F766E)],
      ),
      heroGlowTop: Color(0x4D2DD4BF),
      heroGlowBottom: Color(0x3838BDF8),
      primaryButtonGradient: LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [Color(0xFF0D9488), Color(0xFF0F766E)],
      ),
      primaryAction: Color(0xFF0D9488),
      surface: Color(0xFFFBFEFE),
      surfaceAlt: Color(0xFFEAF8F5),
      nestedSurface: Color(0xFFE1F3EF),
      inputSurface: Color(0xFFFFFFFF),
      navSurface: Color(0xFFFCFEFE),
      border: Color(0xFFC4E8E1),
      borderStrong: Color(0xFFA2D8CE),
      chip: Color(0xFFDDF2EE),
      accent: Color(0xFF0F766E),
      accentSoft: Color(0xFFD5F3ED),
      textPrimary: _lightText1,
      textSecondary: _lightText2,
      textMuted: _lightText3,
      shadowColor: Color(0x140B3A3D),
      aiCardBorder: Color(0xFF0D9488),
      aiCardGradient: [Color(0xFFE6F7F4), Color(0xFFF2FBF9), Color(0xFFFFFFFF)],
    );
  }

  factory HciModulePalette.driverDark() {
    return const HciModulePalette(
      module: TruckLinkModule.driver,
      isDark: true,
      canvasBase: Color(0xFF07131D),
      canvasGradient: [Color(0xFF09252B), Color(0xFF081B24), Color(0xFF07131D)],
      canvasGlowTop: Color(0x3D14B8A6),
      canvasGlowBottom: Color(0x2438BDF8),
      headerGradient: LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [Color(0xFF062527), Color(0xFF0D5E5B)],
      ),
      statusBarBg: Color(0xFF062527),
      heroGradient: LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [Color(0xFF0B3A3D), Color(0xFF0F5E5B), Color(0xFF0F766E)],
      ),
      heroGlowTop: Color(0x4D2DD4BF),
      heroGlowBottom: Color(0x3838BDF8),
      primaryButtonGradient: LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [Color(0xFF0D9488), Color(0xFF0F766E)],
      ),
      primaryAction: Color(0xFF14B8A6),
      surface: Color(0xFF0E202B),
      surfaceAlt: Color(0xFF132A38),
      nestedSurface: Color(0xFF183344),
      inputSurface: Color(0xFF102430),
      navSurface: Color(0xFF0A1922),
      border: Color(0xFF1F3B4D),
      borderStrong: Color(0xFF2D5168),
      chip: Color(0xFF163040),
      accent: Color(0xFF5EEAD4),
      accentSoft: Color(0x3D0D9488),
      textPrimary: _darkText1,
      textSecondary: _darkText2,
      textMuted: _darkText3,
      shadowColor: Color(0x55000000),
      aiCardBorder: Color(0xFF2DD4BF),
      aiCardGradient: [Color(0xFF0E2E36), Color(0xFF0D252E), Color(0xFF0B1D26)],
    );
  }

  /// KPI tile wash gradient helpers matching `.kpi-tile-blue/mint/amber/indigo`
  LinearGradient kpiGradient(Color lightTop, Color lightMid) {
    if (isDark) {
      return LinearGradient(colors: [surface, surface]);
    }
    return LinearGradient(
      begin: Alignment.topLeft,
      end: Alignment.bottomRight,
      colors: [lightTop, lightMid, const Color(0xFFFFFFFF)],
    );
  }

  @override
  HciModulePalette copyWith({bool? isDark}) => this;

  @override
  HciModulePalette lerp(ThemeExtension<HciModulePalette>? other, double t) {
    if (other is! HciModulePalette) return this;
    return t < 0.5 ? this : other;
  }
}
