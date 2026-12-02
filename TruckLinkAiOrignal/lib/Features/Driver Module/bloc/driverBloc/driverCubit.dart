import 'dart:async';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:geolocator/geolocator.dart';
import 'package:trucklinkai_orignal/Core/Services/appLogger.dart';
import 'package:trucklinkai_orignal/Core/Services/reverseGeocodingService.dart';
import 'package:trucklinkai_orignal/Features/Driver%20Module/Models/driverModel.dart';
import 'package:trucklinkai_orignal/Features/Driver%20Module/Services/driverLocationService.dart';
import 'package:trucklinkai_orignal/Features/Driver%20Module/bloc/driverBloc/driverState.dart';

class DriverCubit extends Cubit<DriverState> {
  DriverCubit() : super(DriverInitialState());

  final FirebaseAuth _auth = FirebaseAuth.instance;
  final FirebaseFirestore _firestore = FirebaseFirestore.instance;

  StreamSubscription<DocumentSnapshot<Map<String, dynamic>>>? _driverSubscription;
  Timer? _idleHeartbeatTimer;

  DriverModel? _currentDriver;
  String? _lastLocationStatus;
  bool _isUpdatingLocation = false;

  /// Fetches and listens to the driver document from Firestore.
  Future<void> fetchDriverData() async {
    try {
      if (isClosed) return;

      emit(DriverLoadingState());

      final currentUser = _auth.currentUser;
      if (currentUser == null) {
        if (!isClosed) {
          emit(DriverErrorState("No authenticated driver found."));
        }
        return;
      }

      final String uid = currentUser.uid;

      _driverSubscription?.cancel();

      // Listen to Driver document in real-time
      _driverSubscription = _firestore
          .collection("Driver")
          .doc(uid)
          .snapshots()
          .listen(
        (snapshot) async {
          if (isClosed) return;

          if (snapshot.exists && snapshot.data() != null) {
            _currentDriver = DriverModel.fromSnapshot(snapshot);
            await _evaluateAndEmitState();
          } else {
            // Document does not exist yet. Initialize with required default values.
            final initialData = DriverModel.createInitialData(
              uid: uid,
              name: currentUser.displayName ?? '',
              email: currentUser.email ?? '',
              phone: currentUser.phoneNumber ?? '',
              role: 'Driver',
            );

            await _firestore.collection("Driver").doc(uid).set(initialData);
          }
        },
        onError: (error) {
          if (!isClosed) {
            emit(DriverErrorState(error.toString()));
          }
        },
      );

      // Trigger location initialization after fetching document
      updateDriverLocation();

      // Phase 2.9: Resume active GPS tracking if ride was in_transit before app restart
      DriverLocationService().resumeIfActiveRide(uid);
      _startIdleHeartbeat();
    } catch (e) {
      if (!isClosed) {
        emit(DriverErrorState(e.toString()));
      }
    }
  }

  /// Evaluates relationship status from Driver document source of truth and emits DriverLoadedState
  Future<void> _evaluateAndEmitState() async {
    if (isClosed || _currentDriver == null) return;

    final driver = _currentDriver!;
    DriverBrokerRelationshipStatus relationshipStatus =
        DriverBrokerRelationshipStatus.noBroker;
    String? brokerName;
    String? targetBrokerId;
    String? targetBrokerName;

    // STATE 4: CONNECTED — Driver document has a non-empty broker_id
    if (driver.brokerId != null && driver.brokerId!.trim().isNotEmpty) {
      relationshipStatus = DriverBrokerRelationshipStatus.connected;
      targetBrokerId = driver.brokerId;

      try {
        final brokerDoc =
            await _firestore.collection("Broker").doc(driver.brokerId).get();
        if (brokerDoc.exists) {
          brokerName = brokerDoc.data()?['name'] as String?;
          targetBrokerName = brokerName;
        }
      } catch (e, stack) {
        AppLogger.error("Failed to fetch broker doc for driver", e, stack, "DriverCubit");
      }
    } else if (driver.requestStatus == 'pending' &&
        driver.activeRequestBrokerId != null &&
        driver.activeRequestBrokerId!.trim().isNotEmpty) {
      // STATE 2: REQUEST PENDING
      relationshipStatus = DriverBrokerRelationshipStatus.requestPending;
      targetBrokerId = driver.activeRequestBrokerId;
      targetBrokerName = driver.activeRequestBrokerName;

      if ((targetBrokerName == null || targetBrokerName.isEmpty) &&
          targetBrokerId != null) {
        try {
          final brokerDoc =
              await _firestore.collection("Broker").doc(targetBrokerId).get();
          if (brokerDoc.exists) {
            targetBrokerName = brokerDoc.data()?['name'] as String?;
          }
        } catch (e, stack) {
          AppLogger.error("Failed to fetch pending broker doc for driver", e, stack, "DriverCubit");
        }
      }
    } else if (driver.requestStatus == 'rejected' &&
        driver.activeRequestBrokerId != null &&
        driver.activeRequestBrokerId!.trim().isNotEmpty) {
      // STATE 3: REQUEST REJECTED
      relationshipStatus = DriverBrokerRelationshipStatus.requestRejected;
      targetBrokerId = driver.activeRequestBrokerId;
      targetBrokerName = driver.activeRequestBrokerName;

      if ((targetBrokerName == null || targetBrokerName.isEmpty) &&
          targetBrokerId != null) {
        try {
          final brokerDoc =
              await _firestore.collection("Broker").doc(targetBrokerId).get();
          if (brokerDoc.exists) {
            targetBrokerName = brokerDoc.data()?['name'] as String?;
          }
        } catch (e, stack) {
          AppLogger.error("Failed to fetch rejected broker doc for driver", e, stack, "DriverCubit");
        }
      }
    } else {
      // STATE 1: NO BROKER
      relationshipStatus = DriverBrokerRelationshipStatus.noBroker;
    }

    if (!isClosed) {
      emit(DriverLoadedState(
        driver: driver,
        brokerName: brokerName,
        locationStatus: _lastLocationStatus,
        relationshipStatus: relationshipStatus,
        targetBrokerId: targetBrokerId,
        targetBrokerName: targetBrokerName,
      ));
    }
  }

  /// Requests device location permission, obtains current latitude and longitude,
  /// writes GPS coordinates to Firestore immediately, and runs decoupled reverse geocoding.
  Future<bool> updateDriverLocation({bool forceAddressLookup = false}) async {
    if (_isUpdatingLocation) return false;
    _isUpdatingLocation = true;

    try {
      final currentUser = _auth.currentUser;
      if (currentUser == null) return false;
      final String uid = currentUser.uid;

      bool serviceEnabled = await Geolocator.isLocationServiceEnabled();
      if (!serviceEnabled) {
        _setLocalLocationStatus("GPS disabled on device. Enable location services to share live updates.");
        return false;
      }

      LocationPermission permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
        if (permission == LocationPermission.denied) {
          _setLocalLocationStatus("Location permission denied");
          return false;
        }
      }

      if (permission == LocationPermission.deniedForever) {
        _setLocalLocationStatus("Location permission permanently denied");
        return false;
      }

      // Permission granted — obtain live position
      Position position = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.high,
          timeLimit: Duration(seconds: 4),
        ),
      );

      // Immediately persist GPS coordinates + timestamp (independent of reverse geocoding)
      final Map<String, dynamic> locationPayload = {
        'driver_latitude': position.latitude,
        'driver_longitude': position.longitude,
        'last_location_update': FieldValue.serverTimestamp(),
        'updated_at': FieldValue.serverTimestamp(),
      };

      await _firestore.collection("Driver").doc(uid).set(locationPayload, SetOptions(merge: true));

      final effectiveBrokerId = _currentDriver?.brokerId;
      if (effectiveBrokerId != null && effectiveBrokerId.isNotEmpty) {
        try {
          await _firestore
              .collection("Broker")
              .doc(effectiveBrokerId)
              .collection("DriverNetwork")
              .doc(uid)
              .set(locationPayload, SetOptions(merge: true));
        } catch (e, stack) {
          AppLogger.error("Failed to sync location to DriverNetwork", e, stack, "DriverCubit");
        }
      }

      _setLocalLocationStatus("Live GPS active");

      // Fire-and-forget reverse geocoding (strictly cached & Cloudflare-safe)
      unawaited(
        _syncCurrentAddress(
          uid: uid,
          brokerId: effectiveBrokerId,
          latitude: position.latitude,
          longitude: position.longitude,
          isBackgroundTracking: !forceAddressLookup,
        ),
      );

      return true;
    } catch (e) {
      _setLocalLocationStatus("Waiting for GPS signal (${e.runtimeType})");
      return false;
    } finally {
      _isUpdatingLocation = false;
    }
  }

  Future<void> _syncCurrentAddress({
    required String uid,
    required String? brokerId,
    required double latitude,
    required double longitude,
    required bool isBackgroundTracking,
  }) async {
    final geo = await ReverseGeocodingService().reverseGeocode(
      latitude,
      longitude,
      isBackgroundTracking: isBackgroundTracking,
    );

    if (geo.notice != null && !isBackgroundTracking) {
      _setLocalLocationStatus(geo.notice!);
    }

    if (!geo.isFallback && geo.address.isNotEmpty) {
      final addrPayload = {
        'current_address': geo.address,
      };
      try {
        await _firestore.collection("Driver").doc(uid).set(addrPayload, SetOptions(merge: true));
        if (brokerId != null && brokerId.isNotEmpty) {
          await _firestore
              .collection("Broker")
              .doc(brokerId)
              .collection("DriverNetwork")
              .doc(uid)
              .set(addrPayload, SetOptions(merge: true));
        }
      } catch (e) {
        AppLogger.warn("Driver address Firestore update skipped: $e", "DriverCubit");
      }
    }
  }

  void _startIdleHeartbeat() {
    _idleHeartbeatTimer?.cancel();
    // Automatic real-time GPS update every 5 seconds while driver is logged in and online
    _idleHeartbeatTimer = Timer.periodic(const Duration(seconds: 5), (_) {
      if (isClosed) {
        _idleHeartbeatTimer?.cancel();
        return;
      }
      final isOnline = _currentDriver == null || !_currentDriver!.isOffline;
      if (!DriverLocationService().isTracking && _auth.currentUser != null && isOnline) {
        updateDriverLocation();
      }
    });
  }

  /// Saves vehicle_number and vehicle_type to Driver Firestore document.
  /// Strictly preserves all other fields.
  Future<bool> saveTruckDetails({
    required String vehicleNumber,
    required String vehicleType,
  }) async {
    try {
      final currentUser = _auth.currentUser;
      if (currentUser == null) {
        if (!isClosed) emit(DriverErrorState("No authenticated driver found."));
        return false;
      }
      final String uid = currentUser.uid;

      final trimmedNumber = vehicleNumber.trim();
      final trimmedType = vehicleType.trim();

      if (trimmedNumber.isEmpty || trimmedType.isEmpty) {
        if (!isClosed) emit(DriverErrorState("Both Vehicle Number and Vehicle Type are required."));
        return false;
      }

      await _firestore.collection("Driver").doc(uid).set({
        'vehicle_number': trimmedNumber,
        'vehicle_type': trimmedType,
        'truck_details_completed': true,
        'onboarding_completed': true,
        'vehicle_available': true,
        'updated_at': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));

      // Also update linked broker's DriverNetwork subcollection if connected
      final effectiveBrokerId = _currentDriver?.brokerId;
      if (effectiveBrokerId != null && effectiveBrokerId.isNotEmpty) {
        try {
          await _firestore
              .collection("Broker")
              .doc(effectiveBrokerId)
              .collection("DriverNetwork")
              .doc(uid)
              .set({
            'vehicle_number': trimmedNumber,
            'vehicle_type': trimmedType,
            'truck_details_completed': true,
            'onboarding_completed': true,
            'vehicle_available': true,
            'updated_at': FieldValue.serverTimestamp(),
          }, SetOptions(merge: true));

          // Maintain vehicle_types array on Broker doc (Phase 2.12)
          await _firestore
              .collection("Broker")
              .doc(effectiveBrokerId)
              .set({
            'vehicle_types': FieldValue.arrayUnion([trimmedType]),
            'vehicleTypes': FieldValue.arrayUnion([trimmedType]),
          }, SetOptions(merge: true));
        } catch (e, stack) {
          AppLogger.error("Failed to sync truck details to Broker", e, stack, "DriverCubit");
        }
      }

      return true;
    } catch (e) {
      if (!isClosed) emit(DriverErrorState("Failed to save truck details: ${e.toString()}"));
      return false;
    }
  }

  /// Updates Driver's availability status ('online' vs 'offline')
  Future<void> updateDriverAvailability(String status) async {
    try {
      final currentUser = _auth.currentUser;
      if (currentUser == null) return;
      final String uid = currentUser.uid;

      final bool isOnline = status == 'online';

      await _firestore.collection("Driver").doc(uid).set({
        'availability_status': status,
        'status': isOnline ? 'active' : 'offline',
        'vehicle_available': isOnline,
        'updated_at': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));

      // Also update linked broker's DriverNetwork if connected
      if (_currentDriver?.brokerId != null && _currentDriver!.brokerId!.isNotEmpty) {
        try {
          await _firestore
              .collection("Broker")
              .doc(_currentDriver!.brokerId)
              .collection("DriverNetwork")
              .doc(uid)
              .set({
            'availability_status': status,
            'status': isOnline ? 'active' : 'offline',
            'vehicle_available': isOnline,
            'updated_at': FieldValue.serverTimestamp(),
          }, SetOptions(merge: true));
        } catch (e, stack) {
          AppLogger.error("Failed to sync availability to Broker DriverNetwork", e, stack, "DriverCubit");
        }
      }

      if (isOnline) {
        _startIdleHeartbeat();
        updateDriverLocation();
      } else {
        _idleHeartbeatTimer?.cancel();
        _idleHeartbeatTimer = null;
        _setLocalLocationStatus("Tracking paused while offline");
      }
    } catch (e) {
      if (!isClosed) emit(DriverErrorState("Failed to update availability: $e"));
    }
  }

  void pauseAutoTracking() {
    _idleHeartbeatTimer?.cancel();
    _idleHeartbeatTimer = null;
  }

  void resumeAutoTracking() {
    if (_auth.currentUser != null && (_currentDriver == null || !_currentDriver!.isOffline)) {
      _startIdleHeartbeat();
      updateDriverLocation();
    }
  }

  void _setLocalLocationStatus(String status) {
    _lastLocationStatus = status;
    _evaluateAndEmitState();
  }

  void stopListening() {
    _idleHeartbeatTimer?.cancel();
    _idleHeartbeatTimer = null;
    _driverSubscription?.cancel();
    _driverSubscription = null;
    _currentDriver = null;
  }

  @override
  Future<void> close() async {
    _idleHeartbeatTimer?.cancel();
    _idleHeartbeatTimer = null;
    await _driverSubscription?.cancel();
    return super.close();
  }
}
