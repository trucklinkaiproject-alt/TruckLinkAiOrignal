import 'package:flutter/material.dart';
import 'package:trucklinkai_orignal/Core/Theme/hciTokens.dart';

class AppTextStyles {
  static const List<String> _fallback = ['Poppins'];

  static TextStyle display({
    double size = 22,
    FontWeight weight = FontWeight.w800,
    Color? color,
    bool tabular = false,
  }) =>
      TextStyle(
        fontFamily: HciBrand.displayFont,
        fontFamilyFallback: _fallback,
        fontSize: size,
        fontWeight: weight,
        letterSpacing: -0.02 * size,
        color: color,
        fontFeatures: tabular ? const [FontFeature.tabularFigures()] : null,
      );

  static TextStyle body({
    double size = 13,
    FontWeight weight = FontWeight.w400,
    Color? color,
    bool tabular = false,
    double? height,
  }) =>
      TextStyle(
        fontFamily: HciBrand.bodyFont,
        fontFamilyFallback: _fallback,
        fontSize: size,
        fontWeight: weight,
        color: color,
        height: height,
        fontFeatures: tabular ? const [FontFeature.tabularFigures()] : null,
      );

  static const TextStyle mainheading = TextStyle(
    fontFamily: HciBrand.displayFont,
    fontFamilyFallback: _fallback,
    fontSize: 20,
    fontWeight: FontWeight.w700,
    letterSpacing: -0.3,
    color: Color(0xFF0B192C),
  );

  static const TextStyle subheading = TextStyle(
    fontFamily: HciBrand.bodyFont,
    fontFamilyFallback: _fallback,
    fontSize: 14,
    fontWeight: FontWeight.w500,
    color: Color(0xFF42546C),
  );
}
