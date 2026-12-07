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

  /// Validates whether [latitude] and [longitude] are finite, within valid
  /// geographic bounds, and not the uninitialized (0.0, 0.0) origin.
  static bool areValidCoordinates(double? latitude, double? longitude) {
    if (latitude == null || longitude == null) return false;
    if (!latitude.isFinite || !longitude.isFinite) return false;
    if (latitude < -90.0 || latitude > 90.0) return false;
    if (longitude < -180.0 || longitude > 180.0) return false;
    if (latitude == 0.0 && longitude == 0.0) return false;
    return true;
  }

  static final RegExp _rawCoordPattern = RegExp(
    r'^\s*(?:lat(?:itude)?\s*[:=]?\s*)?-?\d+(?:\.\d+)?\s*[,•|/;\s]+\s*(?:lng|lon|longitude)?\s*[:=]?\s*-?\d+(?:\.\d+)?\s*$',
    caseSensitive: false,
  );

  /// Returns true only when [address] is a meaningful human-readable place/address
  /// and not empty, a UI placeholder, or a raw coordinate string.
  static bool isValidReadableAddress(String? address) {
    if (address == null) return false;
    final trimmed = address.trim();
    if (trimmed.length < 3) return false;
    final lower = trimmed.toLowerCase();
    const placeholders = {
      'selected location',
      'custom map location',
      'live gps coordinates',
      'locating...',
      'tap on map or move pin',
      'unknown',
      'address not specified',
      'location not specified',
    };
    if (placeholders.contains(lower)) return false;
    if (_rawCoordPattern.hasMatch(trimmed)) return false;
    // Must contain at least one letter (not just numbers/punctuation/coords).
    if (!RegExp(r'[a-zA-Z\u0600-\u06FF]').hasMatch(trimmed)) return false;
    return true;
  }

  /// Resolves a human-readable address cleanly.
  /// Never throws; returns [isFallback: true] on invalid coordinates or lookup failure.
  Future<ReverseGeocodeResult> reverseGeocode(
    double latitude,
    double longitude, {
    bool isBackgroundTracking = true,
  }) async {
    if (!areValidCoordinates(latitude, longitude)) {
      return const ReverseGeocodeResult(
        city: '',
        address: '',
        displayName: '',
        title: '',
        subtitle: '',
        country: '',
        isFallback: true,
        notice: 'Invalid coordinates selected.',
      );
    }

    final now = DateTime.now();

    // 1. Distance cache check: reuse cached valid address if moved < 50m
    if (_lastLat != null &&
        _lastLng != null &&
        _lastResult != null &&
        !_lastResult!.isFallback &&
        isValidReadableAddress(_lastResult!.address)) {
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

    // 2. Cooldown check after Cloudflare / HTTP 403 / 429 / 5xx blocks (background only)
    if (isBackgroundTracking &&
        _cooldownUntil != null &&
        now.isBefore(_cooldownUntil!)) {
      return _preserveOrFallback(
        latitude,
        longitude,
        allowPreserveLastResult: true,
        notice: 'Address service temporarily throttled; live GPS coordinates updated.',
      );
    }

    // 3. Throttle check (background only)
    if (isBackgroundTracking &&
        _lastAttemptAt != null &&
        now.difference(_lastAttemptAt!) < minBackgroundInterval) {
      return _preserveOrFallback(
        latitude,
        longitude,
        allowPreserveLastResult: true,
      );
    }

    if (isBackgroundTracking && _inFlight != null) {
      return _inFlight!;
    }

    _lastAttemptAt = now;
    if (!isBackgroundTracking) {
      // Interactive map picks must never reuse an in-flight lookup from another point
      // or fall back to an unrelated previous location's address.
      return _performLookup(
        latitude,
        longitude,
        allowPreserveLastResult: false,
      );
    }

    final future = _performLookup(
      latitude,
      longitude,
      allowPreserveLastResult: true,
    );
    _inFlight = future;
    try {
      return await future;
    } finally {
      _inFlight = null;
    }
  }

  Future<ReverseGeocodeResult> _performLookup(
    double latitude,
    double longitude, {
    bool allowPreserveLastResult = true,
  }) async {
    // Prefer OS-native geocoder on mobile platforms to avoid HTTP/Cloudflare blocks.
    if (!kIsWeb) {
      try {
        final placemarks = await native_geocoding
            .placemarkFromCoordinates(latitude, longitude)
            .timeout(const Duration(seconds: 5));
        if (placemarks.isNotEmpty) {
          final p = placemarks.first;
          final parts = <String>[];
          void addNativePart(String? raw) {
            final value = (raw ?? '').trim();
            if (value.isEmpty) return;
            if (!parts.any((e) => e.toLowerCase() == value.toLowerCase())) {
              parts.add(value);
            }
          }

          addNativePart(p.name);
          addNativePart(p.street);
          addNativePart(p.thoroughfare);
          addNativePart(p.subLocality);
          addNativePart(p.locality);
          addNativePart(p.subAdministrativeArea);
          addNativePart(p.administrativeArea);
          addNativePart(p.country);

          final String city = (p.locality ??
                  p.subAdministrativeArea ??
                  p.administrativeArea ??
                  '')
              .trim();
          final String address = parts.join(', ');
          final String title = ((p.subLocality ?? '').trim().isNotEmpty
                  ? p.subLocality!
                  : ((p.thoroughfare ?? '').trim().isNotEmpty
                      ? p.thoroughfare!
                      : ((p.name ?? '').trim().isNotEmpty ? p.name! : city)))
              .trim();

          if (isValidReadableAddress(address)) {
            final result = ReverseGeocodeResult(
              city: city.isNotEmpty ? city : title,
              address: address,
              displayName: address,
              title: title.isNotEmpty ? title : address.split(',').first.trim(),
              subtitle: address,
              country: (p.country ?? '').trim(),
            );
            _lastLat = latitude;
            _lastLng = longitude;
            _lastResult = result;
            return result;
          }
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
        if (decoded is Map<String, dynamic> && decoded['error'] == null) {
          final result = _parseNominatimMap(decoded, latitude, longitude);
          if (!result.isFallback && isValidReadableAddress(result.address)) {
            _lastLat = latitude;
            _lastLng = longitude;
            _lastResult = result;
            _cooldownUntil = null;
            return result;
          }
          return _preserveOrFallback(
            latitude,
            longitude,
            allowPreserveLastResult: allowPreserveLastResult,
            notice: 'No readable address was found for these coordinates.',
          );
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
          allowPreserveLastResult: allowPreserveLastResult,
          notice:
              'Address lookup service is temporarily busy. Please try again.',
        );
      }
    } catch (e) {
      debugPrint('[ReverseGeocodingService] Nominatim request failed: $e');
      return _preserveOrFallback(
        latitude,
        longitude,
        allowPreserveLastResult: allowPreserveLastResult,
        notice:
            'Unable to reach the address lookup service. Check your connection and try again.',
      );
    }

    return _preserveOrFallback(
      latitude,
      longitude,
      allowPreserveLastResult: allowPreserveLastResult,
      notice: 'Unable to identify this location. Please try again.',
    );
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

    final String houseNumber = (addr['house_number'] ?? '').toString().trim();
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

    final String rawRoad =
        (addr['road'] ?? addr['pedestrian'] ?? addr['highway'] ?? '')
            .toString()
            .trim();
    final String road = (houseNumber.isNotEmpty && rawRoad.isNotEmpty)
        ? '$houseNumber $rawRoad'
        : rawRoad;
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
            '')
        .toString()
        .trim();
    final String district = (addr['district'] ??
            addr['county'] ??
            addr['state_district'] ??
            addr['state'] ??
            '')
        .toString()
        .trim();
    final String country = (addr['country'] ?? '').toString().trim();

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
    addPart(district);
    addPart(country);

    final String rawDisplay = (data['display_name'] ?? '').toString().trim();
    final String cleanAddress =
        parts.isNotEmpty ? parts.join(', ') : rawDisplay;

    if (!isValidReadableAddress(cleanAddress)) {
      return const ReverseGeocodeResult(
        city: '',
        address: '',
        displayName: '',
        title: '',
        subtitle: '',
        country: '',
        isFallback: true,
        notice: 'No readable address returned for this location.',
      );
    }

    final String title = poi.isNotEmpty
        ? poi
        : (road.isNotEmpty
            ? road
            : (neighbourhood.isNotEmpty
                ? neighbourhood
                : (city.isNotEmpty
                    ? city
                    : cleanAddress.split(',').first.trim())));

    return ReverseGeocodeResult(
      city: city.isNotEmpty
          ? city
          : (district.isNotEmpty ? district : title),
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
    bool allowPreserveLastResult = true,
    String? notice,
  }) {
    if (allowPreserveLastResult &&
        _lastResult != null &&
        !_lastResult!.isFallback) {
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
      city: '',
      address: '',
      displayName: '',
      title: '',
      subtitle: coordLabel,
      country: '',
      isFallback: true,
      notice: notice,
    );
  }
}

