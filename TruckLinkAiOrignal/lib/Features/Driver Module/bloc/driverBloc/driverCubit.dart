import 'dart:async';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:trucklinkai_orignal/Core/Services/appLogger.dart';
import 'package:trucklinkai_orignal/Features/Driver%20Module/Models/driverModel.dart';
import 'package:trucklinkai_orignal/Features/Driver%20Module/Services/driverLocationService.dart';
import 'package:trucklinkai_orignal/Features/Driver%20Module/bloc/driverBloc/driverState.dart';

class DriverCubit extends Cubit<DriverState> {
  DriverCubit() : super(DriverInitialState());

  final FirebaseAuth _auth = FirebaseAuth.instance;
  final FirebaseFirestore _firestore = FirebaseFirestore.instance;

  StreamSubscription<DocumentSnapshot<Map<String, dynamic>>>? _driverSubscription;

  DriverModel? _currentDriver;

  bool _hasNonLocationProfileChanged(DriverModel prev, DriverModel next) {
    return prev.driverId != next.driverId ||
        prev.brokerId != next.brokerId ||
        prev.brokerName != next.brokerName ||
        prev.vehicleNumber != next.vehicleNumber ||
        prev.vehicleType != next.vehicleType ||
        prev.vehicleAvailable != next.vehicleAvailable ||
        prev.truckDetailsCompleted != next.truckDetailsCompleted ||
        prev.onboardingCompleted != next.onboardingCompleted ||
        prev.driverRating != next.driverRating ||
        prev.totalTrips != next.totalTrips ||
        prev.completedTrips != next.completedTrips ||
        prev.cancelledTrips != next.cancelledTrips ||
        prev.name != next.name ||
        prev.email != next.email ||
        prev.phone != next.phone ||
        prev.role != next.role ||
        prev.uid != next.uid ||
        prev.activeRequestBrokerId != next.activeRequestBrokerId ||
        prev.activeRequestBrokerName != next.activeRequestBrokerName ||
        prev.requestStatus != next.requestStatus ||
        prev.availabilityStatus != next.availabilityStatus ||
        prev.manualOffline != next.manualOffline ||
        prev.trackingEnabled != next.trackingEnabled ||
        prev.isOnlineFlag != next.isOnlineFlag;
  }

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

      // Listen to Driver document in real-time; ignore pure GPS-only updates so
      // the dashboard never reloads when DriverLocationCubit writes coordinates.
      _driverSubscription = _firestore
          .collection("Driver")
          .doc(uid)
          .snapshots()
          .listen(
        (snapshot) async {
          if (isClosed) return;

          if (snapshot.exists && snapshot.data() != null) {
            final next = DriverModel.fromSnapshot(snapshot);
            final prev = _currentDriver;
            _currentDriver = next;
            unawaited(DriverLocationService().restoreIfPersistedAndEligible(
              driverId: next.driverId,
              brokerId: next.brokerId,
              manualOffline: next.manualOffline,
              firestoreTrackingEnabled: next.trackingEnabled,
              availabilityStatus: next.availabilityStatus,
            ));
            if (prev == null || _hasNonLocationProfileChanged(prev, next)) {
              await _evaluateAndEmitState();
            }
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

      // Phase 2.9: Resume active GPS tracking if ride was in_transit before app restart
      DriverLocationService().resumeIfActiveRide(uid);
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
        relationshipStatus: relationshipStatus,
        targetBrokerId: targetBrokerId,
        targetBrokerName: targetBrokerName,
      ));
    }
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

  /// Updates Driver's availability status ('online' vs 'offline') and synchronizes
  /// the persistent background [DriverLocationService].
  Future<bool> updateDriverAvailability(String status) async {
    try {
      final currentUser = _auth.currentUser;
      if (currentUser == null) return false;
      final String uid = currentUser.uid;
      final String? brokerId = _currentDriver?.brokerId;
      final bool isOnline = status == 'online';

      if (isOnline) {
        final bool started = await DriverLocationService().startOnlinePresence(
          driverId: uid,
          brokerId: brokerId,
          forceImmediateFetch: true,
        );
        if (!started) {
          return false;
        }
      } else {
        await DriverLocationService().stopOnlinePresence(isManual: true);
      }

      final Map<String, dynamic> statusPayload = {
        'availability_status': status,
        'status': isOnline ? 'active' : 'offline',
        'is_online': isOnline,
        'manual_offline': !isOnline,
        'tracking_enabled': isOnline,
        'vehicle_available': isOnline,
        'last_seen': FieldValue.serverTimestamp(),
        if (isOnline) 'last_heartbeat': FieldValue.serverTimestamp(),
        'updated_at': FieldValue.serverTimestamp(),
      };

      await _firestore
          .collection("Driver")
          .doc(uid)
          .set(statusPayload, SetOptions(merge: true));

      // Also update linked broker's DriverNetwork if connected
      if (brokerId != null && brokerId.isNotEmpty) {
        try {
          await _firestore
              .collection("Broker")
              .doc(brokerId)
              .collection("DriverNetwork")
              .doc(uid)
              .set(statusPayload, SetOptions(merge: true));
        } catch (e, stack) {
          AppLogger.error(
              "Failed to sync availability to Broker DriverNetwork",
              e,
              stack,
              "DriverCubit");
        }
      }
      return true;
    } catch (e) {
      if (!isClosed) emit(DriverErrorState("Failed to update availability: $e"));
      return false;
    }
  }

  void stopListening() {
    _driverSubscription?.cancel();
    _driverSubscription = null;
    _currentDriver = null;
  }

  @override
  Future<void> close() async {
    await _driverSubscription?.cancel();
    return super.close();
  }
}
