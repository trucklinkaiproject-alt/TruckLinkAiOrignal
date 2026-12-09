import 'dart:convert';
import 'dart:js_interop';
import 'dart:js_interop_unsafe';

typedef WebPresenceEventCallback = void Function(String eventType, String? uid);

/// Flutter Web bridge delegating background Driver presence heartbeats to
/// [window.TruckLinkPresenceBridge] (Dedicated Worker + SharedWorker + Web Locks).
class WebHeartbeatBridge {
  static final List<WebPresenceEventCallback> _listeners = [];
  static bool _bridgeHookRegistered = false;

  static JSObject? get _bridge {
    try {
      final JSAny? raw = globalContext['TruckLinkPresenceBridge'];
      if (raw != null && raw.isA<JSObject>()) {
        return raw as JSObject;
      }
    } catch (_) {}
    return null;
  }

  static bool get isDocumentHidden {
    final bridge = _bridge;
    if (bridge == null) return false;
    try {
      final JSAny? res = bridge.callMethod<JSAny?>('isDocumentHidden'.toJS);
      if (res != null && res.isA<JSBoolean>()) {
        return (res as JSBoolean).toDart;
      }
    } catch (_) {}
    return false;
  }

  static void startTabRelay() {
    final bridge = _bridge;
    if (bridge == null) return;
    try {
      bridge.callMethod<JSAny?>('startRelay'.toJS);
    } catch (_) {}
  }

  static void start({
    required String uid,
    String? brokerId,
    required String projectId,
    required String apiKey,
    required String idToken,
    String? refreshToken,
    int intervalMs = 10000,
  }) {
    final bridge = _bridge;
    if (bridge == null) return;
    try {
      final payload = jsonEncode({
        'uid': uid,
        'brokerId': brokerId ?? '',
        'projectId': projectId,
        'apiKey': apiKey,
        'idToken': idToken,
        'refreshToken': refreshToken ?? '',
        'intervalMs': intervalMs,
      });
      bridge.callMethod<JSAny?>('start'.toJS, payload.toJS);
    } catch (_) {}
  }

  static void updateTokens({
    required String uid,
    String? brokerId,
    required String idToken,
    String? refreshToken,
  }) {
    final bridge = _bridge;
    if (bridge == null) return;
    try {
      final payload = jsonEncode({
        'uid': uid,
        'brokerId': ?brokerId,
        'idToken': idToken,
        'refreshToken': refreshToken ?? '',
      });
      bridge.callMethod<JSAny?>('updateTokens'.toJS, payload.toJS);
    } catch (_) {}
  }

  static void beatNow() {
    final bridge = _bridge;
    if (bridge == null) return;
    try {
      bridge.callMethod<JSAny?>('beatNow'.toJS);
    } catch (_) {}
  }

  static void stop({String? uid}) {
    final bridge = _bridge;
    if (bridge == null) return;
    try {
      bridge.callMethod<JSAny?>('stop'.toJS, (uid ?? '').toJS);
    } catch (_) {}
  }

  static void registerEventListener(WebPresenceEventCallback callback) {
    if (!_listeners.contains(callback)) {
      _listeners.add(callback);
    }
    if (_bridgeHookRegistered) return;

    final bridge = _bridge;
    if (bridge == null) return;
    _bridgeHookRegistered = true;

    try {
      final jsCallback = ((JSString jsonStr) {
        try {
          final decoded = jsonDecode(jsonStr.toDart);
          if (decoded is Map<String, dynamic>) {
            final type = (decoded['type'] ?? '').toString();
            final uid = decoded['uid']?.toString();
            for (final listener in List<WebPresenceEventCallback>.from(_listeners)) {
              listener(type, uid);
            }
          }
        } catch (_) {}
      }).toJS;
      bridge.callMethod<JSAny?>('registerEventCallback'.toJS, jsCallback);
    } catch (_) {
      _bridgeHookRegistered = false;
    }
  }
}
