import 'dart:async';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:trucklinkai_orignal/Features/Broker%20Module/bloc/brokerDriverNetworkBloc/brokerDriverNetworkState.dart';

class BrokerDriverPresence {
  final bool isEmailVerified;
  final bool isNetworkActive;
  final bool isOnline;
  final bool isOnTrip;
  final bool isAvailableForAssignment;
  final String verificationLabel;
  final String networkStatusLabel;
  final String presenceLabel;
  final String availabilityLabel;

  const BrokerDriverPresence({
    required this.isEmailVerified,
    required this.isNetworkActive,
    required this.isOnline,
    required this.isOnTrip,
    required this.isAvailableForAssignment,
    required this.verificationLabel,
    required this.networkStatusLabel,
    required this.presenceLabel,
    required this.availabilityLabel,
  });
}

class BrokerDriverNetworkCubit extends Cubit<BrokerDriverNetworkState> {
  BrokerDriverNetworkCubit() : super(BrokerDriverNetworkInitialState());

  static const Duration heartbeatStaleThreshold = Duration(seconds: 120);

  static const Set<String> _activeRideStatuses = {
    'accepted_by_driver',
    'in_transit',
    'in_progress',
    'picked_up',
    'driver_assigned',
    'started',
  };

  final FirebaseAuth _auth = FirebaseAuth.instance;
  final FirebaseFirestore _firestore = FirebaseFirestore.instance;

  StreamSubscription<QuerySnapshot<Map<String, dynamic>>>? _networkSubscription;
  StreamSubscription<QuerySnapshot<Map<String, dynamic>>>? _driversSubscription;
  StreamSubscription<QuerySnapshot<Map<String, dynamic>>>? _activeOrdersSubscription;
  Timer? _heartbeatCheckTimer;

  Map<String, Map<String, dynamic>> _networkDocs = {};
  Map<String, Map<String, dynamic>> _liveDriverDocs = {};
  Set<String> _activeRideDriverIds = {};

  static DateTime? _parseTimestamp(dynamic raw) {
    if (raw == null) return null;
    if (raw is Timestamp) return raw.toDate();
    if (raw is DateTime) return raw;
    if (raw is int) return DateTime.fromMillisecondsSinceEpoch(raw);
    if (raw is String && raw.trim().isNotEmpty) {
      return DateTime.tryParse(raw.trim());
    }
    return null;
  }

  static double? _parseCoord(dynamic raw) {
    if (raw == null) return null;
    if (raw is num) return raw.toDouble();
    return double.tryParse(raw.toString());
  }

  static bool hasValidCoordinates(Map<String, dynamic> driver) {
    final lat = _parseCoord(
      driver['driver_latitude'] ?? driver['latitude'] ?? driver['lat'],
    );
    final lng = _parseCoord(
      driver['driver_longitude'] ?? driver['longitude'] ?? driver['lng'],
    );
    if (lat == null || lng == null) return false;
    if (!lat.isFinite || !lng.isFinite) return false;
    if (lat < -90.0 || lat > 90.0 || lng < -180.0 || lng > 180.0) return false;
    if (lat == 0.0 && lng == 0.0) return false;
    return true;
  }

  /// Evaluates Email Verification, Broker Network Membership, Online/Offline
  /// Presence, and Assignment Availability (`Available` / `Unavailable` / `On Ride`)
  /// as strictly separate dimensions.
  static BrokerDriverPresence evaluatePresence(
    Map<String, dynamic> driver, {
    DateTime? now,
  }) {
    final accountStatus =
        (driver['status'] ?? '').toString().toLowerCase().trim();
    final verifStr =
        (driver['verification_status'] ?? '').toString().toLowerCase().trim();
    final netStr =
        (driver['network_status'] ?? '').toString().toLowerCase().trim();
    final reqStr =
        (driver['request_status'] ?? '').toString().toLowerCase().trim();

    // 1. Email Verification Status — never treat missing/undefined as verified
    final bool isCreatedByAdmin =
        driver['created_by_admin'] == true || driver['createdByAdmin'] == true;
    final dynamic adminVerifiedFlag =
        driver['email_verified_by_admin'] ?? driver['emailVerifiedByAdmin'];
    final dynamic rawVerified = driver['email_verified'];
    final bool explicitlyUnverified = rawVerified == false ||
        verifStr.contains('waiting') ||
        verifStr.contains('unverified') ||
        verifStr.contains('not verified') ||
        accountStatus == 'unverified' ||
        accountStatus == 'waiting_for_email_verification' ||
        netStr == 'pending_verification';

    final bool isEmailVerified =
        (isCreatedByAdmin && adminVerifiedFlag != false) ||
            (!explicitlyUnverified && rawVerified == true);
    final String verificationLabel =
        isEmailVerified ? 'Verified' : 'Waiting for Verification';

    // Check onboarding / truck details completion
    final String vType = (driver['vehicle_type'] ?? driver['vehicleType'] ?? '').toString().trim();
    final String vNum = (driver['vehicle_number'] ?? driver['vehicleNumber'] ?? '').toString().trim();
    final bool hasVehicleDetails = vType.isNotEmpty && vType.toLowerCase() != 'null' && vNum.isNotEmpty && vNum.toLowerCase() != 'null';
    final bool isOnboarded = driver['truck_details_completed'] == true ||
        driver['onboarding_completed'] == true ||
        hasVehicleDetails;

    // 2. Broker Network Membership Status
    String networkStatusLabel;
    bool isNetworkActive = false;
    if (!isEmailVerified) {
      networkStatusLabel = 'Pending Verification';
    } else if (netStr == 'rejected' || reqStr == 'rejected') {
      networkStatusLabel = 'Rejected';
    } else if (netStr == 'removed') {
      networkStatusLabel = 'Removed';
    } else if (reqStr == 'pending' ||
        netStr == 'pending_broker_response' ||
        netStr == 'pending') {
      networkStatusLabel = 'Waiting for Broker Response';
    } else {
      networkStatusLabel = 'Active';
      isNetworkActive = true;
    }

    if (accountStatus == 'blocked' ||
        accountStatus == 'suspended' ||
        accountStatus == 'deleted' ||
        accountStatus == 'inactive' ||
        !isEmailVerified ||
        !isNetworkActive) {
      return BrokerDriverPresence(
        isEmailVerified: isEmailVerified,
        isNetworkActive: isNetworkActive,
        isOnline: false,
        isOnTrip: false,
        isAvailableForAssignment: false,
        verificationLabel: verificationLabel,
        networkStatusLabel: networkStatusLabel,
        presenceLabel: 'Offline',
        availabilityLabel: 'Unavailable',
      );
    }

    // Check heartbeat & coordinates for real-time presence
    final availStatus =
        (driver['availability_status'] ?? '').toString().toLowerCase().trim();
    DateTime? latestHeartbeat;
    for (final raw in [
      driver['last_heartbeat'],
      driver['last_seen'],
      driver['last_location_update'],
    ]) {
      final parsed = _parseTimestamp(raw);
      if (parsed != null &&
          (latestHeartbeat == null || parsed.isAfter(latestHeartbeat))) {
        latestHeartbeat = parsed;
      }
    }
    final DateTime refNow = now ?? DateTime.now();
    final bool hasFreshHeartbeat = latestHeartbeat != null &&
        refNow.difference(latestHeartbeat) <= heartbeatStaleThreshold;
    final bool hasLivePresence = driver['manual_offline'] != true &&
        hasValidCoordinates(driver) &&
        hasFreshHeartbeat;

    final bool hasActiveOrder = driver['has_active_ride'] == true ||
        (driver['current_order_id'] ?? '').toString().trim().isNotEmpty;
    final bool isOnTrip = hasActiveOrder ||
        availStatus == 'on_ride' ||
        availStatus == 'onride' ||
        availStatus == 'on_trip' ||
        availStatus == 'ontrip' ||
        availStatus == 'busy' ||
        driver['availability'] == 'onTrip';

    // 3. On Ride (assignment status preserved even if driver closes app)
    if (isOnTrip) {
      final bool isConnectedNow =
          hasLivePresence && (availStatus == 'online' || availStatus.contains('ride') || availStatus.contains('trip') || availStatus == 'busy');
      return BrokerDriverPresence(
        isEmailVerified: true,
        isNetworkActive: true,
        isOnline: isConnectedNow,
        isOnTrip: true,
        isAvailableForAssignment: false,
        verificationLabel: 'Verified',
        networkStatusLabel: 'Active',
        presenceLabel: isConnectedNow ? 'Online' : 'Offline',
        availabilityLabel: 'On Ride',
      );
    }

    // 4. Online / Offline & Assignment Availability
    if (availStatus != 'online' || !hasLivePresence || !isOnboarded) {
      return const BrokerDriverPresence(
        isEmailVerified: true,
        isNetworkActive: true,
        isOnline: false,
        isOnTrip: false,
        isAvailableForAssignment: false,
        verificationLabel: 'Verified',
        networkStatusLabel: 'Active',
        presenceLabel: 'Offline',
        availabilityLabel: 'Unavailable',
      );
    }

    final bool isAvailableForAssignment = driver['vehicle_available'] != false;

    return BrokerDriverPresence(
      isEmailVerified: true,
      isNetworkActive: true,
      isOnline: true,
      isOnTrip: false,
      isAvailableForAssignment: isAvailableForAssignment,
      verificationLabel: 'Verified',
      networkStatusLabel: 'Active',
      presenceLabel: 'Online',
      availabilityLabel: isAvailableForAssignment ? 'Available' : 'Unavailable',
    );
  }

  void _emitMergedDrivers() {
    if (isClosed) return;
    final List<Map<String, dynamic>> merged = [];
    for (final entry in _networkDocs.entries) {
      final live = _liveDriverDocs[entry.key];
      final bool hasActiveRide = _activeRideDriverIds.contains(entry.key);
      merged.add({
        'id': entry.key,
        ...entry.value,
        if (live != null) ...live,
        if (hasActiveRide) 'has_active_ride': true,
      });
    }
    emit(BrokerDriverNetworkLoadedState(merged));
  }

  /// Fetches and listens in real-time to accepted network Drivers belonging ONLY
  /// to the currently logged-in Broker, merging authoritative `/Driver` presence
  /// and active assigned orders.
  Future<void> fetchNetworkDrivers() async {
    try {
      if (isClosed) return;
      emit(BrokerDriverNetworkLoadingState());

      final currentUser = _auth.currentUser;
      if (currentUser == null) {
        if (!isClosed) {
          emit(BrokerDriverNetworkErrorState("No authenticated Broker found."));
        }
        return;
      }

      final String brokerId = currentUser.uid;

      await _networkSubscription?.cancel();
      await _driversSubscription?.cancel();
      await _activeOrdersSubscription?.cancel();
      _heartbeatCheckTimer?.cancel();
      _heartbeatCheckTimer = null;
      _networkDocs = {};
      _liveDriverDocs = {};
      _activeRideDriverIds = {};

      _networkSubscription = _firestore
          .collection("Broker")
          .doc(brokerId)
          .collection("DriverNetwork")
          .snapshots()
          .listen(
        (snapshot) {
          if (isClosed) return;
          _networkDocs = {
            for (final doc in snapshot.docs)
              doc.id: Map<String, dynamic>.from(doc.data()),
          };
          _emitMergedDrivers();
        },
        onError: (error) {
          if (!isClosed) {
            emit(BrokerDriverNetworkErrorState(error.toString()));
          }
        },
      );

      _driversSubscription = _firestore
          .collection("Driver")
          .where("broker_id", isEqualTo: brokerId)
          .snapshots()
          .listen(
        (snapshot) {
          if (isClosed) return;
          _liveDriverDocs = {
            for (final doc in snapshot.docs)
              doc.id: Map<String, dynamic>.from(doc.data()),
          };
          _emitMergedDrivers();
        },
        onError: (_) {
          // Non-fatal: DriverNetwork listener continues updating.
        },
      );

      _activeOrdersSubscription = _firestore
          .collection("Broker")
          .doc(brokerId)
          .collection("IncomingRequests")
          .snapshots()
          .listen(
        (snapshot) {
          if (isClosed) return;
          final Set<String> activeIds = {};
          for (final doc in snapshot.docs) {
            final data = doc.data();
            final status = (data['status'] ?? '').toString().toLowerCase().trim();
            if (_activeRideStatuses.contains(status)) {
              final did = (data['assigned_driver_id'] ??
                      data['assignedDriverId'] ??
                      data['driver_id'] ??
                      data['driverId'] ??
                      '')
                  .toString()
                  .trim();
              if (did.isNotEmpty) {
                activeIds.add(did);
              }
            }
          }
          _activeRideDriverIds = activeIds;
          _emitMergedDrivers();
        },
        onError: (_) {
          // Non-fatal: Driver status falls back to Driver/DriverNetwork fields.
        },
      );

      // Periodic presence check so stale driver heartbeats (> 120s after crash/kill)
      // expire cleanly in Broker UI without waiting for another Firestore write.
      _heartbeatCheckTimer = Timer.periodic(
        const Duration(seconds: 20),
        (_) {
          if (!isClosed && _networkDocs.isNotEmpty) {
            _emitMergedDrivers();
          }
        },
      );
    } catch (e) {
      if (!isClosed) {
        emit(BrokerDriverNetworkErrorState(e.toString()));
      }
    }
  }

  void stopListening() {
    _heartbeatCheckTimer?.cancel();
    _heartbeatCheckTimer = null;
    _networkSubscription?.cancel();
    _networkSubscription = null;
    _driversSubscription?.cancel();
    _driversSubscription = null;
    _activeOrdersSubscription?.cancel();
    _activeOrdersSubscription = null;
  }

  @override
  Future<void> close() async {
    _heartbeatCheckTimer?.cancel();
    _heartbeatCheckTimer = null;
    await _networkSubscription?.cancel();
    await _driversSubscription?.cancel();
    await _activeOrdersSubscription?.cancel();
    return super.close();
  }
}
