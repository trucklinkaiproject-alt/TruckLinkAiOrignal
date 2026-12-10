// lib/Core/Services/recommendationApiService.dart
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:http/http.dart' as http;
import 'package:trucklinkai_orignal/Core/Services/appLogger.dart';
import 'package:trucklinkai_orignal/Features/User%20Module/Models/brokerRecommendationModel.dart';
import 'package:trucklinkai_orignal/Features/User%20Module/Models/userRequestDataModel.dart';

class RecommendationApiService {
  static final RecommendationApiService _instance = RecommendationApiService._internal();
  factory RecommendationApiService() => _instance;
  RecommendationApiService._internal();

  /// Default production Render HTTPS endpoint
  static const String kDefaultProductionUrl =
      'https://trucklink-ai-recommendations.onrender.com';

  /// Compile-time environment override via `--dart-define=REC_API_URL=https://...`
  static const String _envApiUrl = String.fromEnvironment('REC_API_URL');

  /// Runtime custom base URL override (e.g. from user settings or local debug switch)
  static String? customBaseUrl;

  /// Flag indicating whether to route traffic to the deployed production HTTPS endpoint
  /// Defaults to true for production readiness; set to false for local loopback emulator testing.
  static bool useProduction = true;

  /// Configure the production Render endpoint URL dynamically
  static void configureProductionUrl(String renderHttpsUrl) {
    customBaseUrl = renderHttpsUrl.trim().replaceAll(RegExp(r'/+$'), '');
    useProduction = true;
    AppLogger.info("Configured recommendation API URL: $customBaseUrl", "RecommendationApiService");
  }

  /// Switch to local development server (10.0.2.2 on Android emulator, 127.0.0.1 on Desktop/Web)
  static void useLocalDevelopment() {
    useProduction = false;
    customBaseUrl = null;
    AppLogger.info("Switched recommendation API to local development mode", "RecommendationApiService");
  }

  /// Resolves the effective base URL
  static String get baseUrl {
    // 1. Explicit runtime override
    if (customBaseUrl != null && customBaseUrl!.isNotEmpty) {
      return customBaseUrl!;
    }
    // 2. Compile-time `--dart-define=REC_API_URL=...`
    if (_envApiUrl.isNotEmpty) {
      return _envApiUrl;
    }
    // 3. Production HTTPS endpoint (Render)
    if (useProduction || const bool.fromEnvironment('dart.vm.product')) {
      return kDefaultProductionUrl;
    }
    // 4. Local development fallback
    try {
      if (Platform.isAndroid) {
        // Android emulator loopback to host machine
        return 'http://10.0.2.2:8000';
      }
    } catch (_) {
      // Fallback for Web/desktop
    }
    return 'http://127.0.0.1:8000';
  }

  static DateTime? _lastWarmUp;
  static Future<bool>? _warmUpInFlight;

  /// Wakes the Render free-tier service (it sleeps after 15 min idle and
  /// takes ~30-60 s to start). Called when the shipper opens the order form
  /// so the service is usually awake by the time recommendations are needed.
  /// Fire-and-forget; at most once every 5 minutes.
  Future<bool> warmUp() {
    final now = DateTime.now();
    if (_warmUpInFlight != null) return _warmUpInFlight!;
    if (_lastWarmUp != null &&
        now.difference(_lastWarmUp!) < const Duration(minutes: 5)) {
      return Future.value(true);
    }
    _lastWarmUp = now;
    final effectiveBase = baseUrl.replaceAll(RegExp(r'/+$'), '');
    _warmUpInFlight = http
        .get(Uri.parse('$effectiveBase/health'))
        .timeout(const Duration(seconds: 60))
        .then((res) => res.statusCode == 200)
        .catchError((_) => false)
        .whenComplete(() => _warmUpInFlight = null);
    return _warmUpInFlight!;
  }

  /// Calls POST /recommend on the FastAPI recommendation microservice.
  /// Uses a 45-second timeout for Render free-tier cold starts; on a timeout
  /// it retries once (the service is normally awake by then) and calls
  /// [onColdStartRetry] so the UI can show a "waking up" message.
  Future<List<BrokerRecommendationModel>> getRecommendations({
    required UserRequestDataModel request,
    Duration timeout = const Duration(seconds: 45),
    void Function()? onColdStartRetry,
  }) async {
    try {
      return await _postRecommend(request: request, timeout: timeout);
    } on TimeoutException {
      AppLogger.warn("Recommendation API cold start; retrying once.", "RecommendationApiService");
      onColdStartRetry?.call();
      return _postRecommend(request: request, timeout: const Duration(seconds: 30));
    }
  }

  Future<List<BrokerRecommendationModel>> _postRecommend({
    required UserRequestDataModel request,
    required Duration timeout,
  }) async {
    final effectiveBase = baseUrl.replaceAll(RegExp(r'/+$'), '');
    final url = Uri.parse('$effectiveBase/recommend');

    String? idToken;
    try {
      idToken = await FirebaseAuth.instance.currentUser?.getIdToken();
    } catch (e) {
      AppLogger.warn("Could not retrieve Firebase ID token: $e", "RecommendationApiService");
    }

    final headers = {
      'Content-Type': 'application/json',
      'Accept': 'application/json',
      if (idToken != null && idToken.isNotEmpty) 'Authorization': 'Bearer $idToken',
    };

    final body = jsonEncode({
      'user_uid': request.userUid,
      'pickup_lat': request.pickupLat,
      'pickup_lng': request.pickupLng,
      'drop_lat': request.dropLat,
      'drop_lng': request.dropLng,
      'required_vehicle_type': request.vehicleType,
      'cargo_type': request.itemType,
      'weight': request.weight > 0 ? request.weight : null,
      'quantity': request.quantity > 0 ? request.quantity : null,
      'request_id': request.orderId.isNotEmpty ? request.orderId : null,
    });

    try {
      AppLogger.info("Requesting AI recommendations from: $url", "RecommendationApiService");
      final response = await http.post(url, headers: headers, body: body).timeout(timeout);

      if (response.statusCode == 200) {
        final data = jsonDecode(response.body);
        final List<dynamic> recsRaw = data['recommendations'] ?? [];
        final parsed = recsRaw
            .map((item) => BrokerRecommendationModel.fromJson(item))
            .toList();
        // Ranked best-first; the server caps the list at TOP_K (max 3).
        return parsed.take(3).toList();
      } else {
        AppLogger.error(
          "Recommendation API returned error: ${response.statusCode} - ${response.body}",
          response.body,
          null,
          "RecommendationApiService",
        );
        throw HttpException("Recommendation service returned ${response.statusCode}");
      }
    } on TimeoutException catch (te) {
      AppLogger.warn("Recommendation API timed out after $timeout. Likely Render cold-start wake up.", "RecommendationApiService");
      throw TimeoutException("Recommendation service cold start timed out. Please retry shortly: $te");
    } catch (e, stack) {
      AppLogger.error("Failed to connect to recommendation service", e, stack, "RecommendationApiService");
      rethrow;
    }
  }

  /// Checks if the backend recommendation microservice is online
  Future<bool> checkHealth() async {
    try {
      final effectiveBase = baseUrl.replaceAll(RegExp(r'/+$'), '');
      final url = Uri.parse('$effectiveBase/health');
      final res = await http.get(url).timeout(const Duration(seconds: 10));
      return res.statusCode == 200;
    } catch (_) {
      return false;
    }
  }
}

