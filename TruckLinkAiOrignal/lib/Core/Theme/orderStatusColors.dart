import 'package:flutter/material.dart';

/// Centralized status color system shared across Shipper, Broker, and Driver modules.
/// Supports both Light Mode and Dark Mode with accessible contrast.
class OrderStatusColors {
  OrderStatusColors._();

  static const Color _greenLight = Color(0xFF15803D);
  static const Color _greenDark = Color(0xFF4ADE80);

  static const Color _amberLight = Color(0xFFD97706);
  static const Color _amberDark = Color(0xFFFBBF24);

  static const Color _blueLight = Color(0xFF2563EB);
  static const Color _blueDark = Color(0xFF60A5FA);

  static const Color _purpleLight = Color(0xFF7C3AED);
  static const Color _purpleDark = Color(0xFFA78BFA);

  static const Color _redLight = Color(0xFFDC2626);
  static const Color _redDark = Color(0xFFF87171);

  /// Returns the semantic foreground/accent color for any order or assignment status.
  static Color foreground(String rawStatus, {Brightness brightness = Brightness.light}) {
    final s = rawStatus.trim().toLowerCase();
    final isDark = brightness == Brightness.dark;

    if (s.contains('complet') || s.contains('deliver')) {
      return isDark ? _greenDark : _greenLight;
    }
    if (s.contains('cancel') || s.contains('reject')) {
      return isDark ? _redDark : _redLight;
    }
    if (s.contains('transit') ||
        s.contains('in_progress') ||
        s.contains('in progress') ||
        s.contains('arrived_at_pickup') ||
        s.contains('heading_to_drop')) {
      return isDark ? _purpleDark : _purpleLight;
    }
    if (s.contains('waiting') ||
        s.contains('pending') ||
        s.contains('incoming') ||
        s == 'driver_offer_sent') {
      return isDark ? _amberDark : _amberLight;
    }
    if (s.contains('accept') || s.contains('offer sent') || s == 'offer_sent') {
      return isDark ? _blueDark : _blueLight;
    }
    return isDark ? _amberDark : _amberLight;
  }

  /// Convenience helper using BuildContext's current Theme brightness.
  static Color of(BuildContext context, String rawStatus) {
    return foreground(rawStatus, brightness: Theme.of(context).brightness);
  }

  /// Accessible badge background tint for Light and Dark Mode.
  static Color background(BuildContext context, String rawStatus) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return of(context, rawStatus).withValues(alpha: isDark ? 0.18 : 0.12);
  }

  /// Accessible badge border color for Light and Dark Mode.
  static Color border(BuildContext context, String rawStatus) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return of(context, rawStatus).withValues(alpha: isDark ? 0.45 : 0.30);
  }
}

