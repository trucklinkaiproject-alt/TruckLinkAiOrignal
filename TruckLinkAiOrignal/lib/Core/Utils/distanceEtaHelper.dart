import 'dart:math' as math;
import 'package:geolocator/geolocator.dart';

/// Shared geographic distance and arrival-time estimation utilities.
/// Uses actual coordinates (no hardcoded defaults or fake distances).
class DistanceEtaHelper {
  /// Configurable assumed average truck travel speed in km/h.
  static const double assumedTruckSpeedKmh = 40.0;

  /// Freshness window for live driver coordinates.
  static const Duration freshLocationThreshold = Duration(seconds: 120);

  /// Validates that [lat] and [lng] are finite, within geographic bounds,
  /// and not the uninitialized (0.0, 0.0) origin.
  static bool isValidCoordinatePair(double? lat, double? lng) {
    if (lat == null || lng == null) return false;
    if (!lat.isFinite || !lng.isFinite) return false;
    if (lat < -90.0 || lat > 90.0) return false;
    if (lng < -180.0 || lng > 180.0) return false;
    if (lat == 0.0 && lng == 0.0) return false;
    return true;
  }

  /// Parses a numeric or string coordinate safely.
  static double? parseCoordinate(dynamic raw) {
    if (raw == null) return null;
    if (raw is num) return raw.toDouble();
    return double.tryParse(raw.toString());
  }

  /// Calculates straight-line distance in kilometers between two coordinate pairs.
  /// Returns null if either coordinate pair is invalid.
  static double? distanceKm({
    required double? fromLat,
    required double? fromLng,
    required double? toLat,
    required double? toLng,
  }) {
    if (!isValidCoordinatePair(fromLat, fromLng) ||
        !isValidCoordinatePair(toLat, toLng)) {
      return null;
    }
    final double meters = Geolocator.distanceBetween(
      fromLat!,
      fromLng!,
      toLat!,
      toLng!,
    );
    if (!meters.isFinite) return null;
    return (meters / 1000.0).abs();
  }

  /// Formats an approximate straight-line distance cleanly for Broker cards.
  static String formatApproximateDistance(double km) {
    if (!km.isFinite) return 'Distance Unavailable';
    final double safeKm = km.abs();
    if (safeKm == 0.0) {
      return '~0.0 km away';
    }
    if (safeKm < 0.1) {
      return '~0.1 km away';
    }
    return '~${safeKm.toStringAsFixed(1)} km away';
  }

  /// Formats readable duration from [distanceKm] and [speedKmh].
  static String formatDuration(
    double distanceKm, {
    double speedKmh = assumedTruckSpeedKmh,
  }) {
    if (!distanceKm.isFinite || speedKmh <= 0) {
      return 'Unavailable';
    }
    final double safeKm = distanceKm.abs();
    final int totalMinutes = math.max(1, ((safeKm / speedKmh) * 60).round());
    if (totalMinutes < 60) {
      return '$totalMinutes min';
    }
    final int hours = totalMinutes ~/ 60;
    final int mins = totalMinutes % 60;
    return mins > 0 ? '$hours hr $mins min' : '$hours hr';
  }

  /// Formats an arrival estimate for an assigned driver heading to pickup.
  static String formatArrivalEtaFromDistanceKm(
    double distanceKm, {
    double speedKmh = assumedTruckSpeedKmh,
  }) {
    return 'Arriving in approximately ${formatDuration(distanceKm, speedKmh: speedKmh)}';
  }

  /// Formats a clearly labeled Broker-level nearest-driver estimate when
  /// no specific driver has been assigned yet.
  static String formatNearestDriverEtaFromDistanceKm(
    double distanceKm, {
    double speedKmh = assumedTruckSpeedKmh,
  }) {
    return 'Nearest driver ~${formatDuration(distanceKm, speedKmh: speedKmh)} away';
  }
}
