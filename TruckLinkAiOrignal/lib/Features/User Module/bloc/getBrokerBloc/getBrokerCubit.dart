import 'dart:async';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:trucklinkai_orignal/Core/Services/appLogger.dart';
import 'package:trucklinkai_orignal/Features/User%20Module/bloc/getBrokerBloc/getBrokerState.dart';

class GetBrokerCubit extends Cubit<GetBrokerState> {
  GetBrokerCubit() : super(GetBrokerInitialState());

  final FirebaseFirestore _firestore = FirebaseFirestore.instance;
  List<Map<String, dynamic>> brokers = [];
  Map<String, dynamic> selectedBroker = {};
  StreamSubscription<QuerySnapshot>? _brokerSubscription;
  Timer? _debounceTimer;
  String? _activeVehicleTypeFilter;

  /// Helper to check if a broker account is active (not blocked/suspended) and online
  static bool isBrokerOnline(Map<String, dynamic> brokerData) {
    final accountStatus =
        (brokerData['status'] ?? 'active').toString().toLowerCase().trim();
    if (accountStatus == 'blocked' ||
        accountStatus == 'suspended' ||
        accountStatus == 'inactive' ||
        accountStatus == 'offline') {
      return false;
    }

    final availStatus = (brokerData['availability_status'] ??
            brokerData['status'] ??
            'online')
        .toString()
        .toLowerCase()
        .trim();

    final bool isOffline = availStatus == 'offline' ||
        brokerData['is_online'] == false ||
        brokerData['isOnline'] == false;

    return !isOffline;
  }

  /// Strictly verifies if a driver is active, available/online, and matches requiredVehicleType
  static bool isDriverEligible(
    Map<String, dynamic> driverData,
    String requiredVehicleType,
  ) {
    final String accountStatus =
        (driverData['status'] ?? 'active').toString().toLowerCase().trim();
    if (accountStatus == 'blocked' ||
        accountStatus == 'suspended' ||
        accountStatus == 'inactive' ||
        accountStatus == 'offline' ||
        accountStatus == 'pending') {
      return false;
    }

    final String availStatus = (driverData['availability_status'] ??
            driverData['availabilityStatus'] ??
            'online')
        .toString()
        .toLowerCase()
        .trim();
    if (availStatus == 'offline' ||
        availStatus == 'on_ride' ||
        availStatus == 'on-ride' ||
        availStatus == 'on_trip' ||
        availStatus == 'on-trip' ||
        availStatus == 'busy' ||
        availStatus == 'unavailable') {
      return false;
    }

    final dynamic vAvail = driverData.containsKey('vehicle_available')
        ? driverData['vehicle_available']
        : driverData['vehicleAvailable'];
    final dynamic iAvail = driverData.containsKey('is_available')
        ? driverData['is_available']
        : driverData['isAvailable'];

    if (vAvail == false || iAvail == false) {
      return false;
    }

    final bool hasPositiveAvail =
        availStatus == 'online' || vAvail == true || iAvail == true;
    if (!hasPositiveAvail) return false;

    final String vType = (driverData['vehicle_type'] ??
            driverData['vehicleType'] ??
            driverData['truckType'] ??
            '')
        .toString();

    return matchesVehicleType(vType, requiredVehicleType);
  }

  /// Normalizes vehicle type strings for safe case-insensitive comparison
  static bool matchesVehicleType(
      String? driverVehicleType, String requiredVehicleType) {
    if (driverVehicleType == null || driverVehicleType.trim().isEmpty) {
      return false;
    }
    final cleanDriver = driverVehicleType
        .trim()
        .toLowerCase()
        .replaceAll(' ', '')
        .replaceAll('_', '')
        .replaceAll('-', '');
    final cleanReq = requiredVehicleType
        .trim()
        .toLowerCase()
        .replaceAll(' ', '')
        .replaceAll('_', '')
        .replaceAll('-', '');

    if (cleanDriver == cleanReq) return true;

    // Handle compound names like "Trailer Truck" vs "Trailer"
    if (cleanDriver.contains(cleanReq) || cleanReq.contains(cleanDriver)) {
      if (cleanDriver.startsWith(cleanReq) || cleanDriver.endsWith(cleanReq)) {
        return true;
      }
    }

    return false;
  }

  /// Checks if the Broker has at least one ACTIVE & AVAILABLE driver matching requiredVehicleType.
  /// Merges root /Driver documents over DriverNetwork mirrors so live availability and status always apply.
  static Future<bool> brokerHasRequiredVehicle({
    required FirebaseFirestore firestore,
    required String brokerId,
    required String requiredVehicleType,
  }) async {
    if (brokerId.isEmpty || requiredVehicleType.isEmpty) return false;

    try {
      final Map<String, Map<String, dynamic>> mergedDrivers = {};

      // 1. Baseline from Broker's DriverNetwork subcollection
      final networkSnap = await firestore
          .collection("Broker")
          .doc(brokerId)
          .collection("DriverNetwork")
          .get();

      for (final doc in networkSnap.docs) {
        mergedDrivers[doc.id] = Map<String, dynamic>.from(doc.data());
      }

      // 2. Authoritative live driver documents from root /Driver collection
      final driversSnap = await firestore
          .collection("Driver")
          .where("broker_id", isEqualTo: brokerId)
          .get();

      for (final doc in driversSnap.docs) {
        final data = doc.data();
        if (mergedDrivers.containsKey(doc.id)) {
          mergedDrivers[doc.id] = {...mergedDrivers[doc.id]!, ...data};
        } else {
          mergedDrivers[doc.id] = Map<String, dynamic>.from(data);
        }
      }

      for (final driverData in mergedDrivers.values) {
        // Ensure driver is still assigned to this broker
        final String linkedBroker =
            (driverData['broker_id'] ?? driverData['brokerId'] ?? '').toString();
        if (linkedBroker.isNotEmpty && linkedBroker != brokerId) {
          continue;
        }
        if (isDriverEligible(driverData, requiredVehicleType)) {
          return true;
        }
      }
    } catch (e, stack) {
      AppLogger.error(
          "GetBrokerCubit error checking broker network vehicles",
          e,
          stack,
          "GetBrokerCubit");
    }

    return false;
  }

  /// Fetches and listens to brokers strictly filtered by:
  /// 1. Broker account is active (not blocked/suspended) and ONLINE
  /// 2. Broker has at least ONE active, available driver matching requiredVehicleType
  void listenToEligibleBrokers(String requiredVehicleType) {
    try {
      if (isClosed) return;
      _activeVehicleTypeFilter = requiredVehicleType.trim();
      emit(GetBrokerLoadingState());

      _brokerSubscription?.cancel();
      _brokerSubscription =
          _firestore.collection("Broker").snapshots().listen(
        (snapshot) {
          if (isClosed) return;

          _debounceTimer?.cancel();
          _debounceTimer = Timer(const Duration(milliseconds: 250), () async {
            if (isClosed) return;

            final allBrokers = snapshot.docs.map((doc) {
              return {
                "id": doc.id,
                "brokerId": doc.id,
                "uid": doc.id,
                ...doc.data(),
              };
            }).toList();

            final targetVehicle =
                _activeVehicleTypeFilter ?? requiredVehicleType;

            // Resolve eligible brokers in parallel by verifying actual genuine drivers
            final checkResults = await Future.wait(allBrokers.map((broker) async {
              // CONDITION 1: Broker must be active (not blocked) and currently Online
              if (!isBrokerOnline(broker)) {
                return null;
              }

              final String brokerId =
                  (broker['brokerId'] ?? broker['uid'] ?? broker['id'] ?? '')
                      .toString();
              if (brokerId.isEmpty) return null;

              // CONDITION 2: Verify at least one genuine active & available driver matches vehicle type
              final bool hasVehicle = await brokerHasRequiredVehicle(
                firestore: _firestore,
                brokerId: brokerId,
                requiredVehicleType: targetVehicle,
              );

              if (hasVehicle) {
                return {
                  ...broker,
                  'matched_vehicle_type': targetVehicle,
                  'is_online': true,
                };
              }

              return null;
            }));

            if (isClosed) return;

            final eligibleBrokers =
                checkResults.whereType<Map<String, dynamic>>().toList();
            brokers = eligibleBrokers;
            emit(GetBrokerLoadedState());
          });
        },
        onError: (e, stack) {
          AppLogger.error(
              "Broker stream error", e, stack, "GetBrokerCubit");
          if (!isClosed) emit(GetBrokerErrorState(e.toString()));
        },
      );
    } catch (e, stack) {
      AppLogger.error(
          "listenToEligibleBrokers error", e, stack, "GetBrokerCubit");
      if (!isClosed) emit(GetBrokerErrorState(e.toString()));
    }
  }

  /// Real-time stream of all active Broker profiles from Firebase (for general browsing)
  void listenToBrokers() {
    try {
      if (isClosed) return;
      _activeVehicleTypeFilter = null;
      emit(GetBrokerLoadingState());

      _brokerSubscription?.cancel();
      _brokerSubscription =
          _firestore.collection("Broker").snapshots().listen(
        (snapshot) {
          if (isClosed) return;

          brokers = snapshot.docs
              .map((doc) => {
                    "id": doc.id,
                    "brokerId": doc.id,
                    "uid": doc.id,
                    ...doc.data(),
                  })
              .where((b) {
                final st = (b['status'] ?? 'active').toString().toLowerCase();
                return st != 'blocked' && st != 'suspended';
              })
              .toList();

          emit(GetBrokerLoadedState());
        },
        onError: (e) {
          if (!isClosed) emit(GetBrokerErrorState(e.toString()));
        },
      );
    } catch (e) {
      if (!isClosed) emit(GetBrokerErrorState(e.toString()));
    }
  }

  Future<void> fetchAllBroker() async {
    listenToBrokers();
  }

  void stopListening() {
    _debounceTimer?.cancel();
    _brokerSubscription?.cancel();
    _brokerSubscription = null;
    brokers.clear();
    selectedBroker.clear();
    _activeVehicleTypeFilter = null;
    if (!isClosed) emit(GetBrokerInitialState());
  }

  @override
  Future<void> close() {
    _debounceTimer?.cancel();
    _brokerSubscription?.cancel();
    return super.close();
  }
}
