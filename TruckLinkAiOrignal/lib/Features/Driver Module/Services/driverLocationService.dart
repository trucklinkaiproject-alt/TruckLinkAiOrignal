import 'dart:async';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:geolocator/geolocator.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:trucklinkai_orignal/Core/Constants/firebase_options.dart';
import 'package:trucklinkai_orignal/Core/Services/appLogger.dart';
import 'package:trucklinkai_orignal/Core/Services/notificationService.dart';
import 'package:trucklinkai_orignal/Core/Services/reverseGeocodingService.dart';
import 'package:trucklinkai_orignal/Features/Driver%20Module/Services/web_heartbeat_bridge.dart';

/// Immutable snapshot of the persistent background [DriverLocationService].
class DriverTrackingSnapshot {
  final bool isOnlinePresenceActive;
  final bool isRideTracking;
  final bool isUpdating;
  final String? driverId;
  final String? brokerId;
  final String? activeOrderId;
  final double? latitude;
  final double? longitude;
  final String? currentAddress;
  final DateTime? lastLocationUpdate;
  final DateTime? lastHeartbeat;
  final String gpsStatus;
  final String statusMessage;

  const DriverTrackingSnapshot({
    this.isOnlinePresenceActive = false,
    this.isRideTracking = false,
    this.isUpdating = false,
    this.driverId,
    this.brokerId,
    this.activeOrderId,
    this.latitude,
    this.longitude,
    this.currentAddress,
    this.lastLocationUpdate,
    this.lastHeartbeat,
    this.gpsStatus = 'offline',
    this.statusMessage = 'Offline',
  });

  bool get isTracking => isOnlinePresenceActive || isRideTracking;

  DriverTrackingSnapshot copyWith({
    bool? isOnlinePresenceActive,
    bool? isRideTracking,
    bool? isUpdating,
    String? driverId,
    bool clearDriverId = false,
    String? brokerId,
    bool clearBrokerId = false,
    String? activeOrderId,
    bool clearActiveOrderId = false,
    double? latitude,
    bool clearCoordinates = false,
    double? longitude,
    String? currentAddress,
    DateTime? lastLocationUpdate,
    DateTime? lastHeartbeat,
    String? gpsStatus,
    String? statusMessage,
  }) {
    return DriverTrackingSnapshot(
      isOnlinePresenceActive:
          isOnlinePresenceActive ?? this.isOnlinePresenceActive,
      isRideTracking: isRideTracking ?? this.isRideTracking,
      isUpdating: isUpdating ?? this.isUpdating,
      driverId: clearDriverId ? null : (driverId ?? this.driverId),
      brokerId: clearBrokerId ? null : (brokerId ?? this.brokerId),
      activeOrderId:
          clearActiveOrderId ? null : (activeOrderId ?? this.activeOrderId),
      latitude: clearCoordinates ? null : (latitude ?? this.latitude),
      longitude: clearCoordinates ? null : (longitude ?? this.longitude),
      currentAddress:
          clearCoordinates ? null : (currentAddress ?? this.currentAddress),
      lastLocationUpdate:
          clearCoordinates ? null : (lastLocationUpdate ?? this.lastLocationUpdate),
      lastHeartbeat: lastHeartbeat ?? this.lastHeartbeat,
      gpsStatus: gpsStatus ?? this.gpsStatus,
      statusMessage: statusMessage ?? this.statusMessage,
    );
  }
}

/// App-wide singleton service managing persistent background Driver Online
/// presence, 2-second GPS & heartbeat synchronization, Android Foreground
/// Service execution, iOS background location streaming, and Active Ride tracking.
///
/// Completely decoupled from Flutter widget lifecycles (`initState`/`dispose`) and
/// route transitions so Drivers stay Online regardless of which module or screen
/// the user visits.
class DriverLocationService {
  static final DriverLocationService _instance =
      DriverLocationService._internal();
  factory DriverLocationService() => _instance;
  DriverLocationService._internal();

  static const String _prefTrackingEnabledKey = 'driver_bg_tracking_enabled';
  static const String _prefTrackingUidKey = 'driver_bg_tracking_uid';
  static const String _prefTrackingBrokerKey = 'driver_bg_tracking_broker';

  /// Firestore write budget (audit APP-07). Every push writes the Driver doc
  /// plus its DriverNetwork mirror (and the active order during a ride), so a
  /// 2-second cadence exhausted the free 20k writes/day with a few drivers.
  ///
  /// * On a ride: at most one push every [rideUpdateInterval].
  /// * Online but idle: one push every [idleUpdateInterval], sooner only when
  ///   the truck has moved [idleMoveThresholdMeters].
  /// Readers treat presence as fresh for 120 s
  /// (BrokerDriverNetworkCubit.heartbeatStaleThreshold), well above both.
  static const Duration rideUpdateInterval = Duration(seconds: 5);
  static const Duration idleUpdateInterval = Duration(seconds: 30);
  static const double rideMoveThresholdMeters = 15.0;
  static const double idleMoveThresholdMeters = 50.0;

  /// Hard floor between two Firestore pushes (except explicit refreshes).
  static const Duration minFirebaseUpdateInterval = rideUpdateInterval;

  /// Heartbeat tick; idle ticks are skipped until [idleUpdateInterval].
  static const Duration heartbeatInterval = rideUpdateInterval;

  /// Platform GPS distance filter (metres) to avoid a callback per metre.
  static const int gpsDistanceFilterMeters = 10;

  // Test-only overrides so timing tests need not wait 30 s of real time.
  Duration? _rideIntervalOverride;
  Duration? _idleIntervalOverride;
  Duration get _rideInterval => _rideIntervalOverride ?? rideUpdateInterval;
  Duration get _idleInterval => _idleIntervalOverride ?? idleUpdateInterval;

  Duration get _currentPushInterval =>
      _isRideTracking ? _rideInterval : _idleInterval;

  /// Arrival proximity threshold in meters (250m) during an active trip.
  static const double arrivalThresholdMeters = 250.0;

  /// Broadcast notifier enabling any Cubit/UI returning to Driver Module to
  /// sync immediately without restarting tracking subscriptions.
  final ValueNotifier<DriverTrackingSnapshot> statusNotifier =
      ValueNotifier<DriverTrackingSnapshot>(const DriverTrackingSnapshot());

  // ── Optional test seams (no side effects in production) ────────────────
  FirebaseFirestore? _firestoreOverride;
  String? Function()? _authUidOverride;
  Future<bool> Function()? _serviceEnabledOverride;
  Future<LocationPermission> Function()? _checkPermissionOverride;
  Future<LocationPermission> Function()? _requestPermissionOverride;
  Future<Position?> Function()? _getCurrentPositionOverride;
  Future<Position?> Function()? _getLastKnownPositionOverride;
  Stream<Position> Function(LocationSettings)? _positionStreamOverride;
  Future<void> Function(String driverId, Map<String, dynamic> payload)?
      _firestoreWriteOverride;
  Future<void> Function(
          String driverId, String? brokerId, Map<String, dynamic> payload)?
      _driverNetworkWriteOverride;
  Future<void> Function(String orderId, Map<String, dynamic> payload)?
      _orderWriteOverride;
  bool _testSkipPlatformStream = false;

  @visibleForTesting
  void configureForTesting({
    FirebaseFirestore? firestore,
    String? Function()? authUidProvider,
    Future<bool> Function()? serviceEnabledProvider,
    Future<LocationPermission> Function()? checkPermissionProvider,
    Future<LocationPermission> Function()? requestPermissionProvider,
    Future<Position?> Function()? getCurrentPositionProvider,
    Future<Position?> Function()? getLastKnownPositionProvider,
    Stream<Position> Function(LocationSettings)? positionStreamProvider,
    Future<void> Function(String driverId, Map<String, dynamic> payload)?
        onWriteDriverDoc,
    Future<void> Function(
            String driverId, String? brokerId, Map<String, dynamic> payload)?
        onWriteDriverNetworkDoc,
    Future<void> Function(String orderId, Map<String, dynamic> payload)?
        onWriteOrderDoc,
    bool skipPlatformStream = false,
    Duration? rideUpdateIntervalOverride,
    Duration? idleUpdateIntervalOverride,
  }) {
    _rideIntervalOverride = rideUpdateIntervalOverride;
    _idleIntervalOverride = idleUpdateIntervalOverride;
    _firestoreOverride = firestore;
    _authUidOverride = authUidProvider;
    _serviceEnabledOverride = serviceEnabledProvider;
    _checkPermissionOverride = checkPermissionProvider;
    _requestPermissionOverride = requestPermissionProvider;
    _getCurrentPositionOverride = getCurrentPositionProvider;
    _getLastKnownPositionOverride = getLastKnownPositionProvider;
    _positionStreamOverride = positionStreamProvider;
    _firestoreWriteOverride = onWriteDriverDoc;
    _driverNetworkWriteOverride = onWriteDriverNetworkDoc;
    _orderWriteOverride = onWriteOrderDoc;
    _testSkipPlatformStream = skipPlatformStream;
  }

  @visibleForTesting
  Future<void> resetForTesting() async {
    await stopTracking(writeOfflineToFirestore: false);
    _rideIntervalOverride = null;
    _idleIntervalOverride = null;
    _firestoreOverride = null;
    _authUidOverride = null;
    _serviceEnabledOverride = null;
    _checkPermissionOverride = null;
    _requestPermissionOverride = null;
    _getCurrentPositionOverride = null;
    _getLastKnownPositionOverride = null;
    _positionStreamOverride = null;
    _firestoreWriteOverride = null;
    _driverNetworkWriteOverride = null;
    _orderWriteOverride = null;
    _testSkipPlatformStream = false;
    statusNotifier.value = const DriverTrackingSnapshot();
  }

  FirebaseFirestore? get _firestore {
    if (_firestoreOverride != null) return _firestoreOverride;
    try {
      return FirebaseFirestore.instance;
    } catch (_) {
      return null;
    }
  }

  String? get _currentAuthUid {
    if (_authUidOverride != null) return _authUidOverride!();
    try {
      return FirebaseAuth.instance.currentUser?.uid;
    } catch (_) {
      return null;
    }
  }

  // ── Internal service state ─────────────────────────────────────────────
  StreamSubscription<Position>? _positionSubscription;
  StreamSubscription<User?>? _webIdTokenSubscription;
  Timer? _heartbeatTimer;
  bool _webBridgeListenerRegistered = false;

  String? _activeOrderId;
  String? _activeDriverId;
  String? _activeBrokerId;
  String? _activeUserUid;
  String? _activeOrderNo;

  double? _pickupLat;
  double? _pickupLng;
  double? _dropLat;
  double? _dropLng;

  bool _isOnlinePresenceActive = false;
  bool _isRideTracking = false;
  bool _isAcquiringPosition = false;
  bool _isCommittingHeartbeat = false;
  bool _streamStartedForRide = false;

  Position? _lastValidPosition;
  DateTime? _lastValidPositionTime;
  DateTime? _lastFirebasePushTime;
  DateTime? _lastAddressLookupTime;
  double? _lastAddressLat;
  double? _lastAddressLng;

  bool _reachedPickup = false;
  bool _reachedDrop = false;

  bool get isTracking => _isOnlinePresenceActive || _isRideTracking;
  bool get isOnlinePresenceActive => _isOnlinePresenceActive;
  bool get isRideTracking => _isRideTracking;
  String? get activeOrderId => _activeOrderId;
  String? get activeDriverId => _activeDriverId;
  String? get activeBrokerId => _activeBrokerId;
  Position? get lastValidPosition => _lastValidPosition;
  DriverTrackingSnapshot get currentSnapshot => statusNotifier.value;

  @visibleForTesting
  bool get hasActivePositionSubscription => _positionSubscription != null;

  @visibleForTesting
  bool get hasActiveHeartbeatTimer =>
      _heartbeatTimer != null && _heartbeatTimer!.isActive;

  void _emitSnapshot(DriverTrackingSnapshot next) {
    statusNotifier.value = next;
  }

  void seedKnownLocation({
    double? latitude,
    double? longitude,
    String? currentAddress,
    DateTime? lastUpdated,
  }) {
    if (!_isValidCoordinates(latitude, longitude)) return;
    _lastValidPosition ??= Position(
      latitude: latitude!,
      longitude: longitude!,
      timestamp: lastUpdated ?? DateTime.now(),
      accuracy: 25.0,
      altitude: 0.0,
      altitudeAccuracy: 0.0,
      heading: 0.0,
      headingAccuracy: 0.0,
      speed: 0.0,
      speedAccuracy: 0.0,
    );
    _emitSnapshot(statusNotifier.value.copyWith(
      latitude: latitude,
      longitude: longitude,
      currentAddress: (currentAddress != null && currentAddress.isNotEmpty)
          ? currentAddress
          : statusNotifier.value.currentAddress,
      lastLocationUpdate: lastUpdated ?? statusNotifier.value.lastLocationUpdate,
    ));
  }

  static String _enabledKeyFor(String uid) => '${_prefTrackingEnabledKey}_$uid';
  static String _brokerKeyFor(String uid) => '${_prefTrackingBrokerKey}_$uid';

  /// Persists the driver's desired Online tracking state so reopening or
  /// returning to the app restores background tracking seamlessly.
  /// Keys are scoped per Driver UID so multi-tab sessions on Web never clear
  /// another Driver tab's state when a User/Broker logs out in a sibling tab.
  Future<void> _persistTrackingState({
    required bool enabled,
    String? driverId,
    String? brokerId,
  }) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final String targetUid =
          (driverId != null && driverId.trim().isNotEmpty)
              ? driverId.trim()
              : (prefs.getString(_prefTrackingUidKey) ?? '');

      if (targetUid.isNotEmpty) {
        await prefs.setBool(_enabledKeyFor(targetUid), enabled);
        if (enabled) {
          await prefs.setString(_brokerKeyFor(targetUid), brokerId ?? '');
        } else {
          await prefs.remove(_brokerKeyFor(targetUid));
        }
      }

      if (enabled && targetUid.isNotEmpty) {
        await prefs.setBool(_prefTrackingEnabledKey, true);
        await prefs.setString(_prefTrackingUidKey, targetUid);
        await prefs.setString(_prefTrackingBrokerKey, brokerId ?? '');
      } else if (!enabled) {
        final String currentGlobalUid =
            prefs.getString(_prefTrackingUidKey) ?? '';
        if (targetUid.isEmpty || currentGlobalUid == targetUid) {
          await prefs.setBool(_prefTrackingEnabledKey, false);
          await prefs.remove(_prefTrackingUidKey);
          await prefs.remove(_prefTrackingBrokerKey);
        }
      }
    } catch (_) {}
  }

  /// Checks whether persisted background tracking is enabled for [uid].
  Future<bool> hasPersistedTrackingEnabledFor(String uid) async {
    if (uid.isEmpty) return false;
    try {
      final prefs = await SharedPreferences.getInstance();
      final bool? scopedEnabled = prefs.getBool(_enabledKeyFor(uid));
      if (scopedEnabled != null) {
        return scopedEnabled;
      }
      final bool enabled = prefs.getBool(_prefTrackingEnabledKey) ?? false;
      final String savedUid = prefs.getString(_prefTrackingUidKey) ?? '';
      return enabled && savedUid == uid;
    } catch (_) {
      return false;
    }
  }

  bool _isValidCoordinates(double? lat, double? lng) {
    if (lat == null || lng == null) return false;
    if (!lat.isFinite || !lng.isFinite) return false;
    if (lat < -90.0 || lat > 90.0 || lng < -180.0 || lng > 180.0) {
      return false;
    }
    if (lat == 0.0 && lng == 0.0) return false;
    return true;
  }

  bool _isValidPosition(Position? pos) =>
      pos != null && _isValidCoordinates(pos.latitude, pos.longitude);

  Future<bool> _isLocationServiceEnabled() async {
    if (_serviceEnabledOverride != null) {
      return _serviceEnabledOverride!();
    }
    return Geolocator.isLocationServiceEnabled();
  }

  Future<LocationPermission> _checkPermission() async {
    if (_checkPermissionOverride != null) {
      return _checkPermissionOverride!();
    }
    return Geolocator.checkPermission();
  }

  Future<LocationPermission> _requestPermission() async {
    if (_requestPermissionOverride != null) {
      return _requestPermissionOverride!();
    }
    return Geolocator.requestPermission();
  }

  Future<Position?> _acquireCurrentPosition({
    Duration timeout = const Duration(seconds: 6),
  }) async {
    if (_getCurrentPositionOverride != null) {
      return _getCurrentPositionOverride!();
    }
    return Geolocator.getCurrentPosition(
      locationSettings: LocationSettings(
        accuracy: LocationAccuracy.high,
        timeLimit: timeout,
      ),
    );
  }

  Future<Position?> _acquireLastKnownPosition() async {
    if (_getLastKnownPositionOverride != null) {
      return _getLastKnownPositionOverride!();
    }
    if (kIsWeb) return null;
    try {
      return await Geolocator.getLastKnownPosition();
    } catch (_) {
      return null;
    }
  }

  LocationSettings _buildPlatformLocationSettings({required bool isRide}) {
    final String notifTitle = isRide
        ? 'Active Trip Tracking Live'
        : 'TruckLink AI • Driver Online';
    final String notifText = isRide
        ? 'Sharing live delivery GPS in background.'
        : 'Online and sharing live GPS with Brokers in background.';

    if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
      return AndroidSettings(
        accuracy: LocationAccuracy.high,
        distanceFilter: gpsDistanceFilterMeters,
        intervalDuration: minFirebaseUpdateInterval,
        foregroundNotificationConfig: ForegroundNotificationConfig(
          notificationTitle: notifTitle,
          notificationText: notifText,
          notificationChannelName: 'Driver Live Tracking',
          notificationIcon: const AndroidResource(
            name: 'ic_launcher',
            defType: 'mipmap',
          ),
          enableWakeLock: true,
          setOngoing: true,
        ),
      );
    }

    if (!kIsWeb &&
        (defaultTargetPlatform == TargetPlatform.iOS ||
            defaultTargetPlatform == TargetPlatform.macOS)) {
      return AppleSettings(
        accuracy: LocationAccuracy.high,
        activityType: ActivityType.automotiveNavigation,
        distanceFilter: gpsDistanceFilterMeters,
        pauseLocationUpdatesAutomatically: false,
        showBackgroundLocationIndicator: true,
        allowBackgroundLocationUpdates: true,
      );
    }

    return const LocationSettings(
      accuracy: LocationAccuracy.high,
      distanceFilter: gpsDistanceFilterMeters,
    );
  }

  Future<String?> _ensureLocationPermissions() async {
    final bool serviceEnabled = await _isLocationServiceEnabled();
    if (!serviceEnabled) {
      return 'Location services are disabled on device. Please enable GPS.';
    }

    LocationPermission permission = await _checkPermission();
    if (permission == LocationPermission.denied) {
      permission = await _requestPermission();
      if (permission == LocationPermission.denied) {
        return 'Location permission denied. Enable location access to stay Online.';
      }
    }

    if (permission == LocationPermission.deniedForever) {
      return 'Location permission permanently denied. Enable it in device Settings.';
    }

    return null;
  }

  /// Starts or maintains persistent background Online presence & 2s location
  /// tracking for [driverId], independent of widget/screen lifecycle.
  /// Calling this repeatedly across navigation or rebuilds is safely idempotent
  /// and never creates duplicate listeners or timers.
  Future<bool> startOnlinePresence({
    required String driverId,
    String? brokerId,
    bool forceImmediateFetch = false,
  }) async {
    if (driverId.isEmpty) return false;

    final String? cleanBrokerId =
        (brokerId != null && brokerId.trim().isNotEmpty) ? brokerId.trim() : null;

    // Duplicate service/stream guard: update metadata without restarting active stream
    if (_isOnlinePresenceActive &&
        _activeDriverId == driverId &&
        _heartbeatTimer != null &&
        _heartbeatTimer!.isActive &&
        (_positionSubscription != null || _testSkipPlatformStream)) {
      if (cleanBrokerId != null) {
        _activeBrokerId = cleanBrokerId;
        await _persistTrackingState(
          enabled: true,
          driverId: driverId,
          brokerId: cleanBrokerId,
        );
      }
      unawaited(_startWebBackgroundKeepalive(
        driverId: driverId,
        brokerId: cleanBrokerId ?? _activeBrokerId,
      ));
      _emitSnapshot(statusNotifier.value.copyWith(
        driverId: driverId,
        brokerId: cleanBrokerId ?? _activeBrokerId,
        isOnlinePresenceActive: true,
      ));
      if (forceImmediateFetch) {
        await refreshNow();
      }
      return true;
    }

    try {
      final String? permError = await _ensureLocationPermissions();
      if (permError != null) {
        _emitSnapshot(statusNotifier.value.copyWith(
          isOnlinePresenceActive: false,
          isUpdating: false,
          gpsStatus: permError.contains('disabled') ? 'disabled' : 'permission_denied',
          statusMessage: permError,
        ));
        return false;
      }

      _activeDriverId = driverId;
      if (cleanBrokerId != null) {
        _activeBrokerId = cleanBrokerId;
      }
      _isOnlinePresenceActive = true;
      await _persistTrackingState(
        enabled: true,
        driverId: driverId,
        brokerId: _activeBrokerId,
      );

      _emitSnapshot(statusNotifier.value.copyWith(
        isOnlinePresenceActive: true,
        driverId: driverId,
        brokerId: _activeBrokerId,
        isUpdating: true,
        gpsStatus: 'acquiring',
        statusMessage: 'Starting live background tracking...',
      ));

      // Acquire initial coordinates (fallback cleanly to lastKnown/cached if unavailable)
      Position? initialPos;
      try {
        initialPos = await _acquireCurrentPosition(
          timeout: const Duration(seconds: 6),
        );
      } catch (_) {
        initialPos = await _acquireLastKnownPosition();
      }

      if (_isValidPosition(initialPos)) {
        _lastValidPosition = initialPos;
        _lastValidPositionTime = DateTime.now();
        await _pushUpdateToFirestore(position: initialPos, force: true);
      } else {
        // Keep last valid coordinates intact & keep Driver Online with heartbeat
        await _pushUpdateToFirestore(
          position: _lastValidPosition,
          gpsTemporarilyUnavailable: true,
          force: true,
        );
      }

      await _ensurePositionStreamRunning(isRide: _isRideTracking);
      _ensureHeartbeatTimerRunning();
      unawaited(_startWebBackgroundKeepalive(
        driverId: driverId,
        brokerId: _activeBrokerId,
      ));
      return true;
    } catch (e, stack) {
      AppLogger.error(
        'DriverLocationService startOnlinePresence error',
        e,
        stack,
        'DriverLocationService',
      );
      return false;
    }
  }

  /// Synchronizes persistent tracking cleanly on app start / login / Driver
  /// document hydration without overriding explicit manual offline state.
  Future<void> restoreIfPersistedAndEligible({
    required String driverId,
    String? brokerId,
    required bool manualOffline,
    required bool firestoreTrackingEnabled,
    required String availabilityStatus,
  }) async {
    if (driverId.isEmpty) return;

    if (manualOffline || availabilityStatus == 'offline') {
      // Do not turn back online behind user's back when manually offline
      await _persistTrackingState(enabled: false, driverId: driverId);
      await _stopWebBackgroundKeepalive(driverId: driverId);
      return;
    }

    final bool persistedLocal = await hasPersistedTrackingEnabledFor(driverId);
    final bool shouldBeActive = firestoreTrackingEnabled ||
        availabilityStatus == 'online' ||
        availabilityStatus == 'on_ride' ||
        persistedLocal;

    if (shouldBeActive && !_isOnlinePresenceActive) {
      await startOnlinePresence(
        driverId: driverId,
        brokerId: brokerId,
      );
    }
  }

  Future<void> _ensurePositionStreamRunning({required bool isRide}) async {
    if (_positionSubscription != null && _streamStartedForRide == isRide) {
      return; // Already running with matching foreground config
    }

    await _positionSubscription?.cancel();
    _positionSubscription = null;

    if (_testSkipPlatformStream) {
      _streamStartedForRide = isRide;
      return;
    }

    final LocationSettings settings = _buildPlatformLocationSettings(isRide: isRide);
    final Stream<Position> stream = _positionStreamOverride != null
        ? _positionStreamOverride!(settings)
        : Geolocator.getPositionStream(locationSettings: settings);

    _streamStartedForRide = isRide;
    _positionSubscription = stream.listen(
      (Position position) {
        if (!_isOnlinePresenceActive && !_isRideTracking) return;
        if (!_isValidPosition(position)) return;

        _lastValidPosition = position;
        _lastValidPositionTime = DateTime.now();

        if (_isRideTracking) {
          _evaluateProximity(position);
        }

        final bool movedSignificantly = statusNotifier.value.latitude != null &&
            statusNotifier.value.longitude != null &&
            Geolocator.distanceBetween(
                  statusNotifier.value.latitude!,
                  statusNotifier.value.longitude!,
                  position.latitude,
                  position.longitude,
                ).abs() >=
                (_isRideTracking
                    ? rideMoveThresholdMeters
                    : idleMoveThresholdMeters);
        final now = DateTime.now();
        final Duration sinceLastPush = _lastFirebasePushTime == null
            ? const Duration(days: 1)
            : now.difference(_lastFirebasePushTime!);
        // Movement can bring a push forward, but never below the hard floor.
        final bool due = sinceLastPush >= _currentPushInterval ||
            (movedSignificantly && sinceLastPush >= _rideInterval);
        if (due) {
          unawaited(_pushUpdateToFirestore(position: position));
        }
      },
      onError: (Object error) {
        AppLogger.warn(
          'DriverLocationService stream notice (preserving last coords): $error',
          'DriverLocationService',
        );
        // Temporary GPS signal loss: keep Driver Online & preserve last coords
        unawaited(_pushUpdateToFirestore(
          position: _lastValidPosition,
          gpsTemporarilyUnavailable: true,
        ));
      },
    );
  }

  void _ensureHeartbeatTimerRunning() {
    if (_heartbeatTimer != null && _heartbeatTimer!.isActive) {
      return;
    }

    _heartbeatTimer = Timer.periodic(_rideInterval, (timer) {
      if (!_isOnlinePresenceActive && !_isRideTracking) {
        timer.cancel();
        _heartbeatTimer = null;
        return;
      }
      unawaited(_onHeartbeatTick());
    });
  }

  Future<void> _onHeartbeatTick() async {
    if (!_isOnlinePresenceActive && !_isRideTracking) return;
    if (_isCommittingHeartbeat) return;

    // Abort safely if user logged out while background service was cleaning up
    final String? authUid = _currentAuthUid;
    if (_authUidOverride != null && (authUid == null || authUid.isEmpty)) {
      await stopTracking(writeOfflineToFirestore: false);
      return;
    }

    // Idle drivers only need a heartbeat every idleUpdateInterval; skip the
    // GPS poll and the write until it is due.
    if (_lastFirebasePushTime != null &&
        DateTime.now().difference(_lastFirebasePushTime!) <
            _currentPushInterval - const Duration(milliseconds: 500)) {
      return;
    }

    _isCommittingHeartbeat = true;
    try {
      final now = DateTime.now();
      final bool webHidden = kIsWeb && WebHeartbeatBridge.isDocumentHidden;
      // A stream fix newer than one push interval is fresh enough: skip the
      // extra GPS poll (saves battery) and send that fix.
      final bool positionFresh = _lastValidPositionTime != null &&
          now.difference(_lastValidPositionTime!) < _rideInterval;

      Position? activePos = _lastValidPosition;
      bool gpsTempUnavailable = false;

      if (!webHidden && !positionFresh && !_isAcquiringPosition) {
        _isAcquiringPosition = true;
        try {
          final polled = await _acquireCurrentPosition(
            timeout: const Duration(milliseconds: 1800),
          );
          if (_isValidPosition(polled)) {
            activePos = polled;
            _lastValidPosition = polled;
            _lastValidPositionTime = DateTime.now();
          } else {
            gpsTempUnavailable = true;
          }
        } catch (_) {
          // GPS unavailable on this tick -> keep Driver Online & retry next beat
          gpsTempUnavailable = true;
        } finally {
          _isAcquiringPosition = false;
        }
      } else if (_lastValidPosition == null) {
        gpsTempUnavailable = true;
      }

      if (_isValidPosition(activePos) && _isRideTracking) {
        _evaluateProximity(activePos!);
      }

      await _pushUpdateToFirestore(
        position: activePos,
        gpsTemporarilyUnavailable: gpsTempUnavailable,
        force: true,
      );
    } finally {
      _isCommittingHeartbeat = false;
    }
  }

  /// Manually refreshes live GPS coordinates & optionally resolves street address.
  Future<bool> refreshNow({bool forceAddressLookup = false}) async {
    final String? driverId = _activeDriverId ?? _currentAuthUid;
    if (driverId == null || driverId.isEmpty) return false;

    final String? permError = await _ensureLocationPermissions();
    if (permError != null) {
      _emitSnapshot(statusNotifier.value.copyWith(
        isUpdating: false,
        gpsStatus: permError.contains('disabled') ? 'disabled' : 'permission_denied',
        statusMessage: permError,
      ));
      return false;
    }

    _emitSnapshot(statusNotifier.value.copyWith(isUpdating: true));
    try {
      final Position? pos = await _acquireCurrentPosition(
        timeout: const Duration(seconds: 8),
      );
      if (_isValidPosition(pos)) {
        _lastValidPosition = pos;
        _lastValidPositionTime = DateTime.now();
        _activeDriverId ??= driverId;
        await _pushUpdateToFirestore(
          position: pos,
          force: true,
          forceAddressLookup: forceAddressLookup,
        );
        return true;
      }
      return false;
    } catch (e) {
      _emitSnapshot(statusNotifier.value.copyWith(
        isUpdating: false,
        gpsStatus: 'temporarily_unavailable',
        statusMessage: 'GPS temporarily unavailable · Retrying in background',
      ));
      return false;
    } finally {
      _emitSnapshot(statusNotifier.value.copyWith(isUpdating: false));
    }
  }

  /// Pushes coordinates & heartbeat atomically to Firestore (throttled).
  /// Preserves last valid coordinates whenever GPS signal drops temporarily.
  Future<void> _pushUpdateToFirestore({
    Position? position,
    bool gpsTemporarilyUnavailable = false,
    bool force = false,
    bool forceAddressLookup = false,
  }) async {
    final String? driverId = _activeDriverId;
    if (driverId == null || driverId.isEmpty) return;
    if (!_isOnlinePresenceActive && !_isRideTracking) return;

    final now = DateTime.now();
    if (!force &&
        _lastFirebasePushTime != null &&
        now.difference(_lastFirebasePushTime!) < _rideInterval) {
      return;
    }
    _lastFirebasePushTime = now;

    final bool hasCoords = _isValidPosition(position);
    final String effectiveAvail = _isRideTracking ? 'on_ride' : 'online';
    final String gpsState = !hasCoords || gpsTemporarilyUnavailable
        ? 'temporarily_unavailable'
        : 'active';

    final Map<String, dynamic> driverPayload = {
      'driver_id': driverId,
      'is_online': true,
      'tracking_enabled': _isOnlinePresenceActive,
      'manual_offline': false,
      'availability_status': effectiveAvail,
      'status': 'active',
      'vehicle_available': !_isRideTracking,
      'gps_status': gpsState,
      'gps_available': !gpsTemporarilyUnavailable && hasCoords,
      'last_heartbeat': FieldValue.serverTimestamp(),
      'last_seen': FieldValue.serverTimestamp(),
      'updated_at': FieldValue.serverTimestamp(),
    };

    if (hasCoords) {
      driverPayload['driver_latitude'] = position!.latitude;
      driverPayload['driver_longitude'] = position.longitude;
      if (!gpsTemporarilyUnavailable) {
        driverPayload['last_location_update'] = FieldValue.serverTimestamp();
      }
    }

    _emitSnapshot(statusNotifier.value.copyWith(
      isOnlinePresenceActive: _isOnlinePresenceActive,
      isRideTracking: _isRideTracking,
      isUpdating: false,
      driverId: driverId,
      brokerId: _activeBrokerId,
      activeOrderId: _activeOrderId,
      latitude: hasCoords ? position!.latitude : statusNotifier.value.latitude,
      longitude: hasCoords ? position!.longitude : statusNotifier.value.longitude,
      lastLocationUpdate: (!gpsTemporarilyUnavailable && hasCoords)
          ? now
          : statusNotifier.value.lastLocationUpdate,
      lastHeartbeat: now,
      gpsStatus: gpsState,
      statusMessage: gpsState == 'active'
          ? 'Live background tracking · 2s updates'
          : 'Online · GPS temporarily unavailable (retrying)',
    ));

    try {
      if (_firestoreWriteOverride != null) {
        await _firestoreWriteOverride!(driverId, driverPayload);
        if (_activeBrokerId != null &&
            _activeBrokerId!.isNotEmpty &&
            _driverNetworkWriteOverride != null) {
          await _driverNetworkWriteOverride!(
            driverId,
            _activeBrokerId,
            driverPayload,
          );
        }
        if (_isRideTracking &&
            _activeOrderId != null &&
            hasCoords &&
            _orderWriteOverride != null) {
          await _orderWriteOverride!(_activeOrderId!, {
            'driver_latitude': position!.latitude,
            'driver_longitude': position.longitude,
            'latitude': position.latitude,
            'longitude': position.longitude,
            'last_location_update': FieldValue.serverTimestamp(),
            'driver_id': driverId,
          });
        }
      } else {
        final db = _firestore;
        if (db == null) return;
        final batch = db.batch();

        final driverRef = db.collection('Driver').doc(driverId);
        batch.set(driverRef, driverPayload, SetOptions(merge: true));

        if (_activeBrokerId != null && _activeBrokerId!.isNotEmpty) {
          final networkRef = db
              .collection('Broker')
              .doc(_activeBrokerId)
              .collection('DriverNetwork')
              .doc(driverId);
          batch.set(networkRef, driverPayload, SetOptions(merge: true));
        }

        if (_isRideTracking && _activeOrderId != null && hasCoords) {
          final orderRef = db.collection('Orders').doc(_activeOrderId);
          batch.set(
            orderRef,
            {
              'driver_latitude': position!.latitude,
              'driver_longitude': position.longitude,
              'latitude': position.latitude,
              'longitude': position.longitude,
              'last_location_update': FieldValue.serverTimestamp(),
              'driver_id': driverId,
            },
            SetOptions(merge: true),
          );
        }

        await batch.commit();
      }

      if (hasCoords && !gpsTemporarilyUnavailable) {
        _maybeResolveAddress(driverId, position!.latitude, position.longitude,
            force: forceAddressLookup);
      }
    } catch (e) {
      AppLogger.warn(
        'DriverLocationService heartbeat sync skipped: $e',
        'DriverLocationService',
      );
    }
  }

  void _maybeResolveAddress(
    String driverId,
    double lat,
    double lng, {
    bool force = false,
  }) {
    final now = DateTime.now();
    final bool recentlyResolved = _lastAddressLookupTime != null &&
        now.difference(_lastAddressLookupTime!) < const Duration(seconds: 60);
    final bool movedLittle = _lastAddressLat != null &&
        _lastAddressLng != null &&
        Geolocator.distanceBetween(
              _lastAddressLat!,
              _lastAddressLng!,
              lat,
              lng,
            ).abs() <
            100.0;

    if (!force && recentlyResolved && movedLittle) return;

    _lastAddressLookupTime = now;
    _lastAddressLat = lat;
    _lastAddressLng = lng;

    unawaited(_resolveAndSyncAddress(driverId, lat, lng, isBackground: !force));
  }

  Future<void> _resolveAndSyncAddress(
    String driverId,
    double lat,
    double lng, {
    required bool isBackground,
  }) async {
    try {
      final geo = await ReverseGeocodingService().reverseGeocode(
        lat,
        lng,
        isBackgroundTracking: isBackground,
      );
      if (!geo.isFallback && geo.address.isNotEmpty) {
        _emitSnapshot(statusNotifier.value.copyWith(currentAddress: geo.address));
        final db = _firestore;
        if (db == null) return;
        final payload = {'current_address': geo.address};
        await db.collection('Driver').doc(driverId).set(payload, SetOptions(merge: true));
        if (_activeBrokerId != null && _activeBrokerId!.isNotEmpty) {
          await db
              .collection('Broker')
              .doc(_activeBrokerId)
              .collection('DriverNetwork')
              .doc(driverId)
              .set(payload, SetOptions(merge: true))
              .catchError((_) {});
        }
      }
    } catch (e) {
      debugPrint('DriverLocationService address sync skipped: $e');
    }
  }

  /// Resumes tracking on app startup if the driver has an active in_transit ride (Phase 2.9).
  Future<void> resumeIfActiveRide(String driverId) async {
    if (_isRideTracking || driverId.isEmpty) return;
    final db = _firestore;
    if (db == null) return;

    try {
      final activeRideSnap = await db
          .collection('Driver')
          .doc(driverId)
          .collection('ReceivedOffers')
          .where('status',
              whereIn: ['in_transit', 'arrived_at_pickup', 'heading_to_drop'])
          .limit(1)
          .get();

      if (activeRideSnap.docs.isNotEmpty) {
        final data = activeRideSnap.docs.first.data();
        final String orderId =
            (data['order_id'] ?? data['orderId'] ?? '').toString();
        if (orderId.isNotEmpty) {
          debugPrint(
            '[DriverLocationService] Resuming background tracking for active ride #$orderId',
          );
          await startTracking(
            orderId: orderId,
            driverId: driverId,
            brokerId: (data['broker_id'] ?? data['brokerId'] ?? '').toString(),
            userUid: (data['user_uid'] ?? data['userUid'] ?? '').toString(),
            orderNo: (data['order_no'] ?? orderId).toString(),
            pickupLat: (data['pickup_lat'] ?? data['pickupLatitude'] as num?)
                ?.toDouble(),
            pickupLng: (data['pickup_lng'] ?? data['pickupLongitude'] as num?)
                ?.toDouble(),
            dropLat:
                (data['drop_lat'] ?? data['dropLatitude'] as num?)?.toDouble(),
            dropLng:
                (data['drop_lng'] ?? data['dropLongitude'] as num?)?.toDouble(),
            reachedPickup: data['reached_pickup'] == true,
            reachedDrop: data['reached_drop'] == true,
          );
        }
      }
    } catch (e) {
      debugPrint('[DriverLocationService] resumeIfActiveRide error: $e');
    }
  }

  /// Starts / upgrades real-time GPS tracking for an active ride while keeping
  /// the unified foreground location stream & 2s heartbeat intact.
  Future<bool> startTracking({
    required String orderId,
    required String driverId,
    required String brokerId,
    required String userUid,
    required String orderNo,
    double? pickupLat,
    double? pickupLng,
    double? dropLat,
    double? dropLng,
    bool reachedPickup = false,
    bool reachedDrop = false,
  }) async {
    try {
      final String? permError = await _ensureLocationPermissions();
      if (permError != null) {
        return false;
      }

      _activeOrderId = orderId;
      _activeDriverId = driverId;
      if (brokerId.trim().isNotEmpty) {
        _activeBrokerId = brokerId.trim();
      }
      _activeUserUid = userUid;
      _activeOrderNo = orderNo;
      _pickupLat = pickupLat;
      _pickupLng = pickupLng;
      _dropLat = dropLat;
      _dropLng = dropLng;
      _reachedPickup = reachedPickup;
      _reachedDrop = reachedDrop;
      _isRideTracking = true;
      _isOnlinePresenceActive = true;

      await _persistTrackingState(
        enabled: true,
        driverId: driverId,
        brokerId: _activeBrokerId,
      );

      try {
        final initialPos = await _acquireCurrentPosition(
          timeout: const Duration(seconds: 8),
        );
        if (_isValidPosition(initialPos)) {
          _lastValidPosition = initialPos;
          _lastValidPositionTime = DateTime.now();
          await _pushUpdateToFirestore(position: initialPos, force: true);
          _evaluateProximity(initialPos!);
        }
      } catch (e) {
        debugPrint('DriverLocationService: Initial ride pos error: $e');
        if (_lastValidPosition != null) {
          await _pushUpdateToFirestore(
            position: _lastValidPosition,
            gpsTemporarilyUnavailable: true,
            force: true,
          );
        }
      }

      await _ensurePositionStreamRunning(isRide: true);
      _ensureHeartbeatTimerRunning();
      unawaited(_startWebBackgroundKeepalive(
        driverId: driverId,
        brokerId: _activeBrokerId,
      ));
      return true;
    } catch (e, stack) {
      AppLogger.error(
        'DriverLocationService startTracking error',
        e,
        stack,
        'DriverLocationService',
      );
      return false;
    }
  }

  /// Stops ONLY the active trip tracking upon ride completion, leaving Online
  /// background presence running cleanly so the Driver remains Online if enabled.
  Future<void> stopRideTrackingOnly({bool keepOnline = true}) async {
    _isRideTracking = false;
    _activeOrderId = null;
    _activeUserUid = null;
    _activeOrderNo = null;
    _pickupLat = null;
    _pickupLng = null;
    _dropLat = null;
    _dropLng = null;
    _reachedPickup = false;
    _reachedDrop = false;

    if (keepOnline && _activeDriverId != null && _activeDriverId!.isNotEmpty) {
      _isOnlinePresenceActive = true;
      await _ensurePositionStreamRunning(isRide: false);
      _ensureHeartbeatTimerRunning();
      await _pushUpdateToFirestore(position: _lastValidPosition, force: true);
    } else {
      await stopTracking(writeOfflineToFirestore: false);
    }
  }

  /// Stops Online presence tracking when Driver manually turns OFF Online status
  /// (unless currently executing an active trip, in which case ride GPS continues).
  Future<void> stopOnlinePresence({bool isManual = true}) async {
    final String? uid = _activeDriverId ?? _currentAuthUid;
    final String? brokerId = _activeBrokerId;

    await _persistTrackingState(enabled: false, driverId: uid);

    if (_isRideTracking) {
      _isOnlinePresenceActive = false;
      _emitSnapshot(statusNotifier.value.copyWith(isOnlinePresenceActive: false));
      return;
    }

    await _stopWebBackgroundKeepalive(driverId: uid);
    await _stopSubscriptionsOnly();

    if (uid != null && uid.isNotEmpty) {
      await _writeOfflineDoc(uid: uid, brokerId: brokerId, isManual: isManual);
    }

    _resetMemoryState(gpsStatus: 'offline', message: 'Offline');
  }

  /// Stops ALL tracking (online presence + active ride) and cleans up
  /// subscriptions & persisted flags — typically invoked on Logout.
  Future<void> stopTracking({bool writeOfflineToFirestore = true}) async {
    final String? uid = _activeDriverId ?? _currentAuthUid;
    final String? brokerId = _activeBrokerId;

    await _persistTrackingState(enabled: false, driverId: uid);
    await _stopWebBackgroundKeepalive(driverId: uid);
    await _stopSubscriptionsOnly();

    if (writeOfflineToFirestore && uid != null && uid.isNotEmpty) {
      await _writeOfflineDoc(uid: uid, brokerId: brokerId, isManual: true);
    }

    _resetMemoryState(
      gpsStatus: 'offline',
      message: 'GPS tracking stopped',
      clearCoords: true,
    );
  }

  Future<void> _stopSubscriptionsOnly() async {
    _isOnlinePresenceActive = false;
    _isRideTracking = false;
    _streamStartedForRide = false;
    _heartbeatTimer?.cancel();
    _heartbeatTimer = null;
    await _positionSubscription?.cancel();
    _positionSubscription = null;
  }

  void _resetMemoryState({
    required String gpsStatus,
    required String message,
    bool clearCoords = false,
  }) {
    _activeOrderId = null;
    _activeDriverId = null;
    _activeBrokerId = null;
    _activeUserUid = null;
    _activeOrderNo = null;
    _pickupLat = null;
    _pickupLng = null;
    _dropLat = null;
    _dropLng = null;
    _lastFirebasePushTime = null;
    _lastAddressLookupTime = null;
    _lastAddressLat = null;
    _lastAddressLng = null;
    _reachedPickup = false;
    _reachedDrop = false;
    _isAcquiringPosition = false;
    _isCommittingHeartbeat = false;
    if (clearCoords) {
      _lastValidPosition = null;
      _lastValidPositionTime = null;
    }

    _emitSnapshot(statusNotifier.value.copyWith(
      isOnlinePresenceActive: false,
      isRideTracking: false,
      isUpdating: false,
      clearDriverId: true,
      clearBrokerId: true,
      clearActiveOrderId: true,
      clearCoordinates: clearCoords,
      gpsStatus: gpsStatus,
      statusMessage: message,
    ));
  }

  Future<void> _writeOfflineDoc({
    required String uid,
    String? brokerId,
    required bool isManual,
  }) async {
    final offlinePayload = <String, dynamic>{
      'is_online': false,
      'tracking_enabled': false,
      'availability_status': 'offline',
      'status': 'offline',
      'vehicle_available': false,
      'gps_status': 'offline',
      'gps_available': false,
      if (isManual) 'manual_offline': true,
      'last_seen': FieldValue.serverTimestamp(),
      'updated_at': FieldValue.serverTimestamp(),
    };

    try {
      if (_firestoreWriteOverride != null) {
        await _firestoreWriteOverride!(uid, offlinePayload);
        if (brokerId != null &&
            brokerId.isNotEmpty &&
            _driverNetworkWriteOverride != null) {
          await _driverNetworkWriteOverride!(uid, brokerId, offlinePayload);
        }
        return;
      }

      final db = _firestore;
      if (db == null) return;

      await db
          .collection('Driver')
          .doc(uid)
          .set(offlinePayload, SetOptions(merge: true));

      if (brokerId != null && brokerId.isNotEmpty) {
        await db
            .collection('Broker')
            .doc(brokerId)
            .collection('DriverNetwork')
            .doc(uid)
            .set(offlinePayload, SetOptions(merge: true))
            .catchError((_) {});
      }
    } catch (e) {
      AppLogger.warn('DriverLocationService offline write skipped: $e', 'DriverLocationService');
    }
  }

  /// Evaluates distance to Pickup and Drop using locally cached flags without Firestore gets.
  void _evaluateProximity(Position position) {
    if (!_isRideTracking || _activeOrderId == null) return;

    if (!_reachedPickup &&
        _pickupLat != null &&
        _pickupLng != null &&
        _pickupLat != 0.0 &&
        _pickupLng != 0.0) {
      final double distToPickup = Geolocator.distanceBetween(
        position.latitude,
        position.longitude,
        _pickupLat!,
        _pickupLng!,
      ).abs();

      if (distToPickup <= arrivalThresholdMeters) {
        _reachedPickup = true;
        unawaited(_onReachedPickup());
      }
    }

    if (!_reachedDrop &&
        _dropLat != null &&
        _dropLng != null &&
        _dropLat != 0.0 &&
        _dropLng != 0.0) {
      final double distToDrop = Geolocator.distanceBetween(
        position.latitude,
        position.longitude,
        _dropLat!,
        _dropLng!,
      ).abs();

      if (distToDrop <= arrivalThresholdMeters) {
        _reachedDrop = true;
        unawaited(_onReachedDrop());
      }
    }
  }

  Future<void> _onReachedPickup() async {
    final db = _firestore;
    if (_activeOrderId == null || db == null) return;
    try {
      final payload = {
        'reached_pickup': true,
        'status': 'arrived_at_pickup',
        'reached_pickup_at': FieldValue.serverTimestamp(),
        'updated_at': FieldValue.serverTimestamp(),
      };

      await db
          .collection('Orders')
          .doc(_activeOrderId)
          .set(payload, SetOptions(merge: true));

      if (_activeBrokerId != null && _activeBrokerId!.isNotEmpty) {
        await db
            .collection('Broker')
            .doc(_activeBrokerId)
            .collection('IncomingRequests')
            .doc(_activeOrderId)
            .set(payload, SetOptions(merge: true));
      }

      if (_activeUserUid != null && _activeUserUid!.isNotEmpty) {
        await db
            .collection('User')
            .doc(_activeUserUid)
            .collection('Requests')
            .doc(_activeOrderId)
            .set(payload, SetOptions(merge: true));

        await NotificationService().sendNotification(
          targetCollection: 'User',
          recipientId: _activeUserUid!,
          type: NotificationTypes.driverArrived,
          title: 'Driver Arrived at Pickup',
          body:
              'Your driver has arrived at the pickup location for Order #${_activeOrderNo ?? _activeOrderId}.',
          notificationId: 'arr_pk_$_activeOrderId',
          orderId: _activeOrderId,
          orderNo: _activeOrderNo,
          senderId: _activeDriverId ?? '',
          receiverRole: 'User',
        );
      }
    } catch (e) {
      debugPrint('DriverLocationService _onReachedPickup error: $e');
    }
  }

  Future<void> _onReachedDrop() async {
    final db = _firestore;
    if (_activeOrderId == null || db == null) return;
    try {
      final payload = {
        'reached_drop': true,
        'reached_drop_at': FieldValue.serverTimestamp(),
        'updated_at': FieldValue.serverTimestamp(),
      };

      await db
          .collection('Orders')
          .doc(_activeOrderId)
          .set(payload, SetOptions(merge: true));

      if (_activeBrokerId != null && _activeBrokerId!.isNotEmpty) {
        await db
            .collection('Broker')
            .doc(_activeBrokerId)
            .collection('IncomingRequests')
            .doc(_activeOrderId)
            .set(payload, SetOptions(merge: true));
      }

      if (_activeUserUid != null && _activeUserUid!.isNotEmpty) {
        await db
            .collection('User')
            .doc(_activeUserUid)
            .collection('Requests')
            .doc(_activeOrderId)
            .set(payload, SetOptions(merge: true));

        await NotificationService().sendNotification(
          targetCollection: 'User',
          recipientId: _activeUserUid!,
          type: NotificationTypes.driverArrived,
          title: 'Driver Arrived at Destination',
          body:
              'Your driver has reached the delivery drop destination for Order #${_activeOrderNo ?? _activeOrderId}.',
          notificationId: 'arr_dp_$_activeOrderId',
          orderId: _activeOrderId,
          orderNo: _activeOrderNo,
          senderId: _activeDriverId ?? '',
          receiverRole: 'User',
        );
      }
    } catch (e) {
      debugPrint('DriverLocationService _onReachedDrop error: $e');
    }
  }

  Future<void> _startWebBackgroundKeepalive({
    required String driverId,
    String? brokerId,
  }) async {
    if (!kIsWeb || _firestoreOverride != null || _authUidOverride != null) {
      return;
    }
    if (driverId.isEmpty) return;

    try {
      if (!_webBridgeListenerRegistered) {
        _webBridgeListenerRegistered = true;
        WebHeartbeatBridge.registerEventListener(_handleWebPresenceEvent);
      }

      final user = FirebaseAuth.instance.currentUser;
      if (user == null || user.uid != driverId) return;

      final String? idToken = await user.getIdToken();
      if (idToken == null || idToken.isEmpty) return;

      WebHeartbeatBridge.start(
        uid: driverId,
        brokerId: brokerId,
        projectId: DefaultFirebaseOptions.web.projectId,
        apiKey: DefaultFirebaseOptions.web.apiKey,
        idToken: idToken,
        refreshToken: user.refreshToken,
        intervalMs: 10000,
      );

      _webIdTokenSubscription ??=
          FirebaseAuth.instance.idTokenChanges().listen((User? refreshedUser) {
        if (!_isOnlinePresenceActive && !_isRideTracking) return;
        if (refreshedUser == null || refreshedUser.uid != _activeDriverId) {
          return;
        }
        unawaited(_syncWebWorkerTokens(
          driverId: refreshedUser.uid,
          brokerId: _activeBrokerId,
        ));
      });
    } catch (e) {
      AppLogger.warn(
        'Web background keepalive setup notice: $e',
        'DriverLocationService',
      );
    }
  }

  Future<void> _syncWebWorkerTokens({
    required String driverId,
    String? brokerId,
  }) async {
    if (!kIsWeb || _firestoreOverride != null || _authUidOverride != null) {
      return;
    }
    try {
      final user = FirebaseAuth.instance.currentUser;
      if (user == null || user.uid != driverId) return;
      final String? idToken = await user.getIdToken();
      if (idToken == null || idToken.isEmpty) return;
      WebHeartbeatBridge.updateTokens(
        uid: driverId,
        brokerId: brokerId,
        idToken: idToken,
        refreshToken: user.refreshToken,
      );
    } catch (_) {}
  }

  Future<void> _stopWebBackgroundKeepalive({String? driverId}) async {
    if (!kIsWeb) return;
    await _webIdTokenSubscription?.cancel();
    _webIdTokenSubscription = null;
    WebHeartbeatBridge.stop(uid: driverId);
  }

  Future<void> _restartWebPositionStream() async {
    if (!kIsWeb || (!_isOnlinePresenceActive && !_isRideTracking)) return;
    try {
      await _positionSubscription?.cancel();
      _positionSubscription = null;
      await _ensurePositionStreamRunning(isRide: _isRideTracking);
    } catch (_) {}
  }

  void _handleWebPresenceEvent(String eventType, String? uid) {
    if (!_isOnlinePresenceActive && !_isRideTracking) return;
    final String? activeId = _activeDriverId;
    if (uid != null &&
        uid.isNotEmpty &&
        activeId != null &&
        uid != activeId) {
      return;
    }

    switch (eventType) {
      case 'hidden':
        WebHeartbeatBridge.beatNow();
        unawaited(_pushUpdateToFirestore(
          position: _lastValidPosition,
          gpsTemporarilyUnavailable: !_isValidPosition(_lastValidPosition),
          force: true,
        ));
        break;
      case 'visible':
        if (activeId != null) {
          unawaited(_syncWebWorkerTokens(
            driverId: activeId,
            brokerId: _activeBrokerId,
          ));
        }
        WebHeartbeatBridge.beatNow();
        unawaited(_onHeartbeatTick());
        final bool gpsStale = _lastValidPositionTime == null ||
            DateTime.now().difference(_lastValidPositionTime!) >
                const Duration(seconds: 10);
        if (gpsStale && !_testSkipPlatformStream) {
          unawaited(_restartWebPositionStream());
        }
        break;
      case 'workerTick':
        if (WebHeartbeatBridge.isDocumentHidden) {
          unawaited(_pushUpdateToFirestore(
            position: _lastValidPosition,
            gpsTemporarilyUnavailable: !_isValidPosition(_lastValidPosition),
            force: true,
          ));
        } else {
          unawaited(_onHeartbeatTick());
        }
        break;
      case 'stoppedRemotely':
        unawaited(() async {
          await _persistTrackingState(enabled: false, driverId: activeId);
          await _stopWebBackgroundKeepalive(driverId: activeId);
          await _stopSubscriptionsOnly();
          _resetMemoryState(gpsStatus: 'offline', message: 'Offline');
        }());
        break;
      default:
        break;
    }
  }
}
