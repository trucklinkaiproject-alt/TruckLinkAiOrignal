import 'dart:async';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:trucklinkai_orignal/Core/Services/appLogger.dart';
import 'package:trucklinkai_orignal/Core/Utils/distanceEtaHelper.dart';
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

  List<Map<String, dynamic>> offlineBrokers = [];

  static DateTime? _parseDriverTimestamp(dynamic raw) {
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

  /// Checks if a driver belongs to the required vehicle type, is verified,
  /// and is not blocked/deleted/pending.
  static bool isDriverVehicleMatch(
    Map<String, dynamic> driverData,
    String requiredVehicleType,
  ) {
    final status = (driverData['status'] ?? 'active').toString().toLowerCase().trim();
    if (status == 'blocked' ||
        status == 'suspended' ||
        status == 'deleted' ||
        status == 'unverified' ||
        status == 'waiting_for_email_verification') {
      return false;
    }
    if (driverData['email_verified'] == false) {
      return false;
    }
    final netStatus =
        (driverData['network_status'] ?? '').toString().toLowerCase().trim();
    if (netStatus == 'pending_verification' ||
        netStatus == 'pending_broker_response' ||
        netStatus == 'rejected' ||
        netStatus == 'removed') {
      return false;
    }

    final req = requiredVehicleType.trim();
    if (req.isEmpty) return true;

    final driverVehicle = (driverData['vehicle_type'] ??
            driverData['vehicleType'] ??
            driverData['truck_type'] ??
            driverData['truckType'] ??
            '')
        .toString();
    return matchesVehicleType(driverVehicle, req);
  }

  /// Strictly verifies that a driver matches the required vehicle type AND is
  /// genuinely online, available, has valid non-zero GPS coordinates, and a fresh presence.
  static bool isDriverStrictlyOnlineAndLocated(
    Map<String, dynamic> driverData,
    String requiredVehicleType,
  ) {
    if (!isDriverVehicleMatch(driverData, requiredVehicleType)) {
      return false;
    }
    if (!isDriverEligible(driverData, requiredVehicleType)) {
      return false;
    }
    if (driverData['manual_offline'] == true) {
      return false;
    }
    final avail = (driverData['availability_status'] ?? '')
        .toString()
        .toLowerCase()
        .trim();
    if (avail == 'offline' ||
        avail == 'unavailable' ||
        avail == 'busy' ||
        avail == 'on_ride' ||
        avail == 'onride' ||
        avail == 'on_trip' ||
        avail == 'ontrip') {
      return false;
    }
    if (driverData['has_active_ride'] == true ||
        (driverData['current_order_id'] ?? '').toString().trim().isNotEmpty ||
        driverData['vehicle_available'] == false ||
        driverData['is_available'] == false) {
      return false;
    }

    final lat = _parseCoord(
      driverData['driver_latitude'] ??
          driverData['latitude'] ??
          driverData['lat'],
    );
    final lng = _parseCoord(
      driverData['driver_longitude'] ??
          driverData['longitude'] ??
          driverData['lng'],
    );
    if (lat == null ||
        lng == null ||
        !lat.isFinite ||
        !lng.isFinite ||
        (lat == 0.0 && lng == 0.0)) {
      return false;
    }

    final lastSeen = _parseDriverTimestamp(
      driverData['last_seen'] ?? driverData['last_location_update'],
    );
    if (lastSeen != null) {
      final ageSeconds = DateTime.now().difference(lastSeen).inSeconds.abs();
      if (ageSeconds > 120 && avail != 'online') {
        return false;
      }
      if (ageSeconds > 120) {
        return false;
      }
    } else if (avail != 'online' && driverData['is_online'] != true) {
      return false;
    }

    return true;
  }

  /// Computes the minimum straight-line distance (km) from [pickupLat]/[pickupLng]
  /// to the closest genuinely available matching driver in [drivers].
  static double? computeNearestAvailableDriverDistanceKm({
    required Iterable<Map<String, dynamic>> drivers,
    required String requiredVehicleType,
    required double? pickupLat,
    required double? pickupLng,
  }) {
    if (!DistanceEtaHelper.isValidCoordinatePair(pickupLat, pickupLng)) {
      return null;
    }
    double? nearestKm;
    for (final driverData in drivers) {
      if (!isDriverStrictlyOnlineAndLocated(driverData, requiredVehicleType)) {
        continue;
      }
      final lat = _parseCoord(
        driverData['driver_latitude'] ??
            driverData['latitude'] ??
            driverData['lat'],
      );
      final lng = _parseCoord(
        driverData['driver_longitude'] ??
            driverData['longitude'] ??
            driverData['lng'],
      );
      final km = DistanceEtaHelper.distanceKm(
        fromLat: pickupLat,
        fromLng: pickupLng,
        toLat: lat,
        toLng: lng,
      );
      if (km != null && (nearestKm == null || km < nearestKm)) {
        nearestKm = km;
      }
    }
    return nearestKm;
  }

  /// Computes the minimum straight-line distance (km) for an Offline Broker's
  /// eligible vehicle-matching drivers with valid non-zero fresh coordinates.
  static double? computeNearestOfflineEligibleDriverDistanceKm({
    required Iterable<Map<String, dynamic>> drivers,
    required String requiredVehicleType,
    required double? pickupLat,
    required double? pickupLng,
  }) {
    if (!DistanceEtaHelper.isValidCoordinatePair(pickupLat, pickupLng)) {
      return null;
    }
    double? nearestKm;
    for (final driverData in drivers) {
      if (!isDriverVehicleMatch(driverData, requiredVehicleType)) continue;
      if (!isDriverEligible(driverData, requiredVehicleType)) continue;
      if (driverData['has_active_ride'] == true ||
          (driverData['current_order_id'] ?? '').toString().trim().isNotEmpty ||
          driverData['vehicle_available'] == false ||
          driverData['is_available'] == false) {
        continue;
      }

      final lat = _parseCoord(
        driverData['driver_latitude'] ??
            driverData['latitude'] ??
            driverData['lat'],
      );
      final lng = _parseCoord(
        driverData['driver_longitude'] ??
            driverData['longitude'] ??
            driverData['lng'],
      );
      if (!DistanceEtaHelper.isValidCoordinatePair(lat, lng)) continue;

      final lastSeen = _parseDriverTimestamp(
        driverData['last_seen'] ?? driverData['last_location_update'],
      );
      if (lastSeen == null) continue;
      if (DateTime.now().difference(lastSeen).inSeconds.abs() > 300) {
        continue;
      }

      final km = DistanceEtaHelper.distanceKm(
        fromLat: pickupLat,
        fromLng: pickupLng,
        toLat: lat,
        toLng: lng,
      );
      if (km != null && (nearestKm == null || km < nearestKm)) {
        nearestKm = km;
      }
    }
    return nearestKm;
  }

  /// Inspects all drivers for a broker and returns counts of vehicle-matching
  /// drivers, strictly online/located matching drivers, and nearest distance.
  static Future<Map<String, dynamic>> inspectBrokerDrivers({
    required FirebaseFirestore firestore,
    required String brokerId,
    required String requiredVehicleType,
    double? pickupLat,
    double? pickupLng,
  }) async {
    int totalDriverCount = 0;
    int onlineDriverCount = 0;
    int offlineDriverCount = 0;
    int availableDriverCount = 0;
    int onRideDriverCount = 0;
    int matchingCount = 0;
    int onlineMatchingCount = 0;
    final Set<String> vehicleTypes = {};
    double? nearestDistanceKm;
    double? nearestOfflineDistanceKm;

    try {
      final Map<String, Map<String, dynamic>> mergedDrivers = {};

      final networkSnap = await firestore
          .collection("Broker")
          .doc(brokerId)
          .collection("DriverNetwork")
          .get();
      for (final doc in networkSnap.docs) {
        mergedDrivers[doc.id] = Map<String, dynamic>.from(doc.data());
      }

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

      final List<Map<String, dynamic>> brokerDrivers = [];
      for (final driverData in mergedDrivers.values) {
        final String linkedBroker =
            (driverData['broker_id'] ?? driverData['brokerId'] ?? '').toString();
        if (linkedBroker.isNotEmpty && linkedBroker != brokerId) {
          continue;
        }
        final String dStatus = (driverData['status'] ?? 'active').toString().toLowerCase().trim();
        if (dStatus == 'blocked' || dStatus == 'suspended' || dStatus == 'deleted') {
          continue;
        }
        brokerDrivers.add(driverData);
        totalDriverCount++;

        final String vType = (driverData['vehicle_type'] ??
                driverData['vehicleType'] ??
                driverData['truck_type'] ??
                driverData['truckType'] ??
                '')
            .toString()
            .trim();
        if (vType.isNotEmpty) {
          vehicleTypes.add(vType);
        }

        final String avail = (driverData['availability_status'] ?? '')
            .toString()
            .toLowerCase()
            .trim();
        final bool isOnRide = avail == 'on_ride' ||
            avail == 'onride' ||
            avail == 'on_trip' ||
            avail == 'ontrip' ||
            avail == 'busy' ||
            driverData['has_active_ride'] == true ||
            (driverData['current_order_id'] ?? '').toString().trim().isNotEmpty;
        if (isOnRide) {
          onRideDriverCount++;
        }

        final bool isStrictlyOnline = isDriverStrictlyOnlineAndLocated(driverData, '');
        final DateTime? lastSeen = _parseDriverTimestamp(
          driverData['last_seen'] ?? driverData['last_location_update'],
        );
        final bool isFreshOnline = driverData['manual_offline'] != true &&
            avail != 'offline' &&
            (avail == 'online' || driverData['is_online'] == true) &&
            (lastSeen == null ||
                DateTime.now().difference(lastSeen).inSeconds.abs() <= 120);

        if (isStrictlyOnline || isFreshOnline) {
          onlineDriverCount++;
        } else {
          offlineDriverCount++;
        }

        if ((isStrictlyOnline || isFreshOnline) &&
            !isOnRide &&
            driverData['vehicle_available'] != false &&
            driverData['is_available'] != false) {
          availableDriverCount++;
        }

        if (isDriverVehicleMatch(driverData, requiredVehicleType)) {
          matchingCount++;
          if (isDriverStrictlyOnlineAndLocated(driverData, requiredVehicleType)) {
            onlineMatchingCount++;
          }
        }
      }

      nearestDistanceKm = computeNearestAvailableDriverDistanceKm(
        drivers: brokerDrivers,
        requiredVehicleType: requiredVehicleType,
        pickupLat: pickupLat,
        pickupLng: pickupLng,
      );
      nearestOfflineDistanceKm = computeNearestOfflineEligibleDriverDistanceKm(
        drivers: brokerDrivers,
        requiredVehicleType: requiredVehicleType,
        pickupLat: pickupLat,
        pickupLng: pickupLng,
      );
    } catch (e, stack) {
      AppLogger.error(
          "GetBrokerCubit error inspecting broker drivers",
          e,
          stack,
          "GetBrokerCubit");
    }

    return {
      'totalDriverCount': totalDriverCount,
      'onlineDriverCount': onlineDriverCount,
      'offlineDriverCount': offlineDriverCount,
      'availableDriverCount': availableDriverCount,
      'onRideDriverCount': onRideDriverCount,
      'matchingCount': matchingCount,
      'onlineMatchingCount': onlineMatchingCount,
      'driverVehicleTypes': vehicleTypes.toList(),
      'nearestDistanceKm': nearestDistanceKm,
      'nearestOfflineDistanceKm': nearestOfflineDistanceKm,
    };
  }

  /// Fetches and listens to brokers strictly filtered by:
  /// 1. Broker account is active (not blocked/suspended)
  /// 2. Broker has at least ONE driver matching requiredVehicleType
  /// Separates brokers into Online Eligible Brokers and Offline Eligible Brokers.
  void listenToEligibleBrokers(
    String requiredVehicleType, {
    double? pickupLat,
    double? pickupLng,
  }) {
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

            final List<Map<String, dynamic>> onlineList = [];
            final List<Map<String, dynamic>> offlineList = [];

            await Future.wait(allBrokers.map((broker) async {
              final st =
                  (broker['status'] ?? 'active').toString().toLowerCase().trim();
              if (st == 'blocked' || st == 'suspended' || st == 'deleted') {
                return;
              }

              final String brokerId =
                  (broker['brokerId'] ?? broker['uid'] ?? broker['id'] ?? '')
                      .toString();
              if (brokerId.isEmpty) return;

              final inspection = await inspectBrokerDrivers(
                firestore: _firestore,
                brokerId: brokerId,
                requiredVehicleType: targetVehicle,
                pickupLat: pickupLat,
                pickupLng: pickupLng,
              );

              final int totalDriverCount =
                  (inspection['totalDriverCount'] as num?)?.toInt() ?? 0;
              final int onlineDriverCount =
                  (inspection['onlineDriverCount'] as num?)?.toInt() ?? 0;
              final int offlineDriverCount =
                  (inspection['offlineDriverCount'] as num?)?.toInt() ?? 0;
              final int availableDriverCount =
                  (inspection['availableDriverCount'] as num?)?.toInt() ?? 0;
              final int onRideDriverCount =
                  (inspection['onRideDriverCount'] as num?)?.toInt() ?? 0;
              final List<String> driverVehicleTypes =
                  (inspection['driverVehicleTypes'] as List?)
                          ?.map((e) => e.toString())
                          .toList() ??
                      const [];
              final int matchingCount = (inspection['matchingCount'] as num?)?.toInt() ?? 0;
              final int onlineMatchingCount =
                  (inspection['onlineMatchingCount'] as num?)?.toInt() ?? 0;
              final double? nearestDistanceKm =
                  inspection['nearestDistanceKm'] as double?;
              final double? nearestOfflineDistanceKm =
                  inspection['nearestOfflineDistanceKm'] as double?;

              final bool brokerIsOnline = isBrokerOnline(broker);
              final bool isOnlineEligible =
                  brokerIsOnline && onlineMatchingCount > 0;

              final enrichedBroker = {
                ...broker,
                'matched_vehicle_type': targetVehicle,
                'totalDriverCount': totalDriverCount,
                'onlineDriverCount': onlineDriverCount,
                'offlineDriverCount': offlineDriverCount,
                'availableDriverCount': availableDriverCount,
                'onRideDriverCount': onRideDriverCount,
                'driverVehicleTypes': driverVehicleTypes,
                'matchingDriverCount': matchingCount,
                'onlineMatchingDriverCount': onlineMatchingCount,
                'nearestDriverDistanceKm': nearestDistanceKm,
                'nearestOfflineDriverDistanceKm': nearestOfflineDistanceKm,
                'broker_presence_online': brokerIsOnline,
                'is_online': isOnlineEligible,
              };

              if (isOnlineEligible) {
                onlineList.add(enrichedBroker);
              } else {
                offlineList.add(enrichedBroker);
              }
            }));

            if (isClosed) return;

            brokers = onlineList;
            offlineBrokers = offlineList;
            emit(GetBrokerLoadedState(
              brokers: onlineList,
              offlineBrokers: offlineList,
            ));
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
          offlineBrokers = [];

          emit(GetBrokerLoadedState(brokers: brokers, offlineBrokers: const []));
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
    offlineBrokers.clear();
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
