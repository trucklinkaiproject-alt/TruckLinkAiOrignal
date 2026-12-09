typedef WebPresenceEventCallback = void Function(String eventType, String? uid);

/// Cross-platform stub used on non-Web targets (Android, iOS, Desktop, VM tests).
class WebHeartbeatBridge {
  static bool get isDocumentHidden => false;

  static void startTabRelay() {}

  static void start({
    required String uid,
    String? brokerId,
    required String projectId,
    required String apiKey,
    required String idToken,
    String? refreshToken,
    int intervalMs = 10000,
  }) {}

  static void updateTokens({
    required String uid,
    String? brokerId,
    required String idToken,
    String? refreshToken,
  }) {}

  static void beatNow() {}

  static void stop({String? uid}) {}

  static void registerEventListener(WebPresenceEventCallback callback) {}
}
