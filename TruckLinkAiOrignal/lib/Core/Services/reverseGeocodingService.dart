import 'dart:convert';
import 'package:flutter/foundation.dart' show debugPrint, kIsWeb;
import 'package:geocoding/geocoding.dart' as native_geocoding;
import 'package:geolocator/geolocator.dart';
import 'package:http/http.dart' as http;

class ReverseGeocodeResult {
  final String city;
  final String address;
  final String displayName;
  final String title;
  final String subtitle;
  final String country;
  final bool isFallback;
  final bool fromCache;
  final String? notice;

  const ReverseGeocodeResult({
    required this.city,
    required this.address,
    required this.displayName,
    required this.title,
    required this.subtitle,
    this.country = 'Pakistan',
    this.isFallback = false,
    this.fromCache = false,
    this.notice,
  });

  Map<String, dynamic> toParsedMap() {
    return {
      'city': city,
      'address': address,
      'display_name': displayName,
      'title': title,
      'subtitle': subtitle,
      'country': country,
      'is_fallback': isFallback,
    };
  }
}

/// Fault-tolerant reverse geocoding service with distance caching,
/// rate-limit/Cloudflare protection, and strict separation from GPS writes.
class ReverseGeocodingService {
  ReverseGeocodingService._internal();
  static final ReverseGeocodingService _instance =
      ReverseGeocodingService._internal();
  factory ReverseGeocodingService() => _instance;

  static const double minMoveDistanceMeters = 50.0;
  static const Duration minBackgroundInterval = Duration(seconds: 30);
  static const Duration minInteractiveInterval = Duration(seconds: 2);
  static const Duration rateLimitCooldown = Duration(minutes: 2);

  double? _lastLat;
  double? _lastLng;
  ReverseGeocodeResult? _lastResult;
  DateTime? _lastAttemptAt;
  DateTime? _cooldownUntil;
  Future<ReverseGeocodeResult>? _inFlight;

  String? get lastKnownAddress =>
      (_lastResult != null && !_lastResult!.isFallback)
          ? _lastResult!.address
          : null;

  /// Resolves a human-readable address cleanly.
  /// Never throws; returns cached/last-known or coordinate summary on error.
  Future<ReverseGeocodeResult> reverseGeocode(
    double latitude,
    double longitude, {
    bool isBackgroundTracking = true,
  }) async {
    final now = DateTime.now();

    // 1. Distance cache check: reuse cached valid address if moved < 50m
    if (_lastLat != null &&
        _lastLng != null &&
        _lastResult != null &&
        !_lastResult!.isFallback) {
      final double moved = Geolocator.distanceBetween(
        _lastLat!,
        _lastLng!,
        latitude,
        longitude,
      );
      if (moved < minMoveDistanceMeters) {
        return ReverseGeocodeResult(
          city: _lastResult!.city,
          address: _lastResult!.address,
          displayName: _lastResult!.displayName,
          title: _lastResult!.title,
          subtitle: _lastResult!.subtitle,
          country: _lastResult!.country,
          isFallback: false,
          fromCache: true,
        );
      }
    }

    // 2. Cooldown check after Cloudflare / HTTP 403 / 429 / 5xx blocks
    if (isBackgroundTracking &&
        _cooldownUntil != null &&
        now.isBefore(_cooldownUntil!)) {
      return _preserveOrFallback(
        latitude,
        longitude,
        notice: 'Address service temporarily throttled; live GPS coordinates updated.',
      );
    }

    // 3. Throttle check
    final Duration minInterval =
        isBackgroundTracking ? minBackgroundInterval : minInteractiveInterval;
    if (isBackgroundTracking &&
        _lastAttemptAt != null &&
        now.difference(_lastAttemptAt!) < minInterval) {
      return _preserveOrFallback(latitude, longitude);
    }

    if (_inFlight != null) {
      return _inFlight!;
    }

    _lastAttemptAt = now;
    final future = _performLookup(latitude, longitude);
    _inFlight = future;
    try {
      return await future;
    } finally {
      _inFlight = null;
    }
  }

  Future<ReverseGeocodeResult> _performLookup(
    double latitude,
    double longitude,
  ) async {
    // Prefer OS-native geocoder on mobile platforms to avoid HTTP/Cloudflare blocks.
    if (!kIsWeb) {
      try {
        final placemarks = await native_geocoding
            .placemarkFromCoordinates(latitude, longitude)
            .timeout(const Duration(seconds: 5));
        if (placemarks.isNotEmpty) {
          final p = placemarks.first;
          final parts = <String>[
            if ((p.subLocality ?? '').trim().isNotEmpty) p.subLocality!.trim(),
            if ((p.thoroughfare ?? '').trim().isNotEmpty) p.thoroughfare!.trim(),
            if ((p.locality ?? '').trim().isNotEmpty) p.locality!.trim(),
            if ((p.administrativeArea ?? '').trim().isNotEmpty)
              p.administrativeArea!.trim(),
            if ((p.country ?? '').trim().isNotEmpty) p.country!.trim(),
          ];
          final String city = (p.locality ??
                  p.subAdministrativeArea ??
                  p.administrativeArea ??
                  'Selected Location')
              .trim();
          final String address = parts.isNotEmpty
              ? parts.join(', ')
              : '${latitude.toStringAsFixed(5)}, ${longitude.toStringAsFixed(5)}';
          final String title =
              (p.subLocality?.trim().isNotEmpty == true ? p.subLocality! : city)
                  .trim();

          final result = ReverseGeocodeResult(
            city: city,
            address: address,
            displayName: address,
            title: title,
            subtitle: address,
            country: (p.country ?? 'Pakistan').trim(),
          );
          _lastLat = latitude;
          _lastLng = longitude;
          _lastResult = result;
          return result;
        }
      } catch (e) {
        debugPrint('[ReverseGeocodingService] Native geocoder fallback: $e');
      }
    }

    // Fallback to OpenStreetMap Nominatim with strict Cloudflare/HTML detection.
    try {
      final uri = Uri.parse(
        'https://nominatim.openstreetmap.org/reverse'
        '?lat=$latitude'
        '&lon=$longitude'
        '&format=jsonv2'
        '&addressdetails=1'
        '&zoom=18',
      );

      final Map<String, String> headers = {
        'Accept': 'application/json',
        'Accept-Language': 'en',
      };
      if (!kIsWeb) {
        headers['User-Agent'] = 'TruckLinkAI-FleetTracker/1.0';
      }

      final response = await http
          .get(uri, headers: headers)
          .timeout(const Duration(seconds: 8));

      final String bodyTrimmed = response.body.trimLeft();
      final bool looksLikeHtmlOrCloudflare =
          bodyTrimmed.startsWith('<') ||
          bodyTrimmed.toLowerCase().contains('cloudflare') ||
          bodyTrimmed.toLowerCase().contains('just a moment');

      if (response.statusCode == 200 && !looksLikeHtmlOrCloudflare) {
        final decoded = jsonDecode(response.body);
        if (decoded is Map<String, dynamic>) {
          final result = _parseNominatimMap(decoded, latitude, longitude);
          _lastLat = latitude;
          _lastLng = longitude;
          _lastResult = result;
          _cooldownUntil = null;
          return result;
        }
      } else if (response.statusCode == 403 ||
          response.statusCode == 429 ||
          response.statusCode >= 500 ||
          looksLikeHtmlOrCloudflare) {
        _cooldownUntil = DateTime.now().add(rateLimitCooldown);
        debugPrint(
          '[ReverseGeocodingService] HTTP ${response.statusCode} rate-limit/Cloudflare response detected; preserving last known address.',
        );
        return _preserveOrFallback(
          latitude,
          longitude,
          notice:
              'Address lookup service is temporarily busy. Live GPS coordinates are still updating.',
        );
      }
    } catch (e) {
      debugPrint('[ReverseGeocodingService] Nominatim request failed: $e');
      return _preserveOrFallback(
        latitude,
        longitude,
        notice:
            'Address lookup unavailable right now. Live GPS coordinates updated.',
      );
    }

    return _preserveOrFallback(latitude, longitude);
  }

  ReverseGeocodeResult _parseNominatimMap(
    Map<String, dynamic> data,
    double latitude,
    double longitude,
  ) {
    final Map<String, dynamic> addr =
        (data['address'] is Map<String, dynamic>)
            ? data['address'] as Map<String, dynamic>
            : <String, dynamic>{};

    final String poi = (addr['university'] ??
            addr['college'] ??
            addr['school'] ??
            addr['hospital'] ??
            addr['building'] ??
            addr['amenity'] ??
            data['name'] ??
            '')
        .toString()
        .trim();

    final String road =
        (addr['road'] ?? addr['pedestrian'] ?? addr['highway'] ?? '')
            .toString()
            .trim();
    final String neighbourhood = (addr['neighbourhood'] ??
            addr['suburb'] ??
            addr['residential'] ??
            addr['quarter'] ??
            addr['sector'] ??
            '')
        .toString()
        .trim();
    final String city = (addr['city'] ??
            addr['town'] ??
            addr['village'] ??
            addr['municipality'] ??
            addr['county'] ??
            addr['state_district'] ??
            addr['state'] ??
            'Selected Location')
        .toString()
        .trim();
    final String country = (addr['country'] ?? 'Pakistan').toString().trim();

    final List<String> parts = [];
    void addPart(String value) {
      if (value.isEmpty) return;
      final exists =
          parts.any((p) => p.toLowerCase() == value.toLowerCase());
      if (!exists) parts.add(value);
    }

    addPart(poi);
    addPart(road);
    addPart(neighbourhood);
    addPart(city);

    final String rawDisplay = (data['display_name'] ?? '').toString().trim();
    final String cleanAddress =
        parts.isNotEmpty
            ? parts.join(', ')
            : (rawDisplay.isNotEmpty
                ? rawDisplay
                : '${latitude.toStringAsFixed(5)}, ${longitude.toStringAsFixed(5)}');

    final String title =
        poi.isNotEmpty
            ? poi
            : (road.isNotEmpty
                ? road
                : (neighbourhood.isNotEmpty ? neighbourhood : city));

    return ReverseGeocodeResult(
      city: city,
      address: cleanAddress,
      displayName: rawDisplay.isNotEmpty ? rawDisplay : cleanAddress,
      title: title,
      subtitle: cleanAddress,
      country: country,
    );
  }

  ReverseGeocodeResult _preserveOrFallback(
    double latitude,
    double longitude, {
    String? notice,
  }) {
    if (_lastResult != null && !_lastResult!.isFallback) {
      return ReverseGeocodeResult(
        city: _lastResult!.city,
        address: _lastResult!.address,
        displayName: _lastResult!.displayName,
        title: _lastResult!.title,
        subtitle: _lastResult!.subtitle,
        country: _lastResult!.country,
        isFallback: false,
        fromCache: true,
        notice: notice,
      );
    }

    final String coordLabel =
        'Lat: ${latitude.toStringAsFixed(5)}, Lng: ${longitude.toStringAsFixed(5)}';
    return ReverseGeocodeResult(
      city: 'Selected Location',
      address: coordLabel,
      displayName: coordLabel,
      title: 'Live GPS Coordinates',
      subtitle: coordLabel,
      isFallback: true,
      notice: notice,
    );
  }
}

