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
  StreamSubscription<QuerySnapshot>? _driverSubscription;
  StreamSubscription<QuerySnapshot>? _completedOrdersSubscription;
  Timer? _debounceTimer;
  Timer? _heartbeatRefreshTimer;
  String? _activeVehicleTypeFilter;
  double? _activePickupLat;
  double? _activePickupLng;
  List<Map<String, dynamic>> _latestBrokerDocs = const [];
  Map<String, Map<String, dynamic>> _latestDriverDocsById = const {};
  Map<String, int> _completedOrderCountsByBroker = const {};
  bool _hasLoadedBrokersSnapshot = false;
  bool _hasLoadedDriversSnapshot = false;

  /// Resolves a broker's display verification badge from explicit flags or verified email status.
  static bool isBrokerVerified(Map<String, dynamic> broker) {
    final String verStatus =
        (broker['verification_status'] ?? '').toString().toLowerCase().trim();
    return broker['isVerified'] == true ||
        broker['is_verified'] == true ||
        broker['email_verified'] == true ||
        broker['email_verified_by_admin'] == true ||
        verStatus.contains('verified');
  }

  /// Resolves a broker's city/location label from available Firestore fields.
  static String resolveBrokerLocation(Map<String, dynamic> broker) {
    for (final key in ['city', 'location', 'address']) {
      final raw = broker[key];
      if (raw != null && raw.toString().trim().isNotEmpty) {
        return raw.toString().trim();
      }
    }
    return '';
  }

  /// Resolves a broker's profile photo URL if available.
  static String resolveBrokerPhotoUrl(Map<String, dynamic> broker) {
    for (final key in [
      'profile_image_url',
      'profileImageUrl',
      'profileImage',
      'photoUrl',
      'image',
    ]) {
      final raw = broker[key];
      if (raw != null && raw.toString().trim().isNotEmpty) {
        return raw.toString().trim();
      }
    }
    return '';
  }

  /// Resolves a broker's live active order count from explicit counters,
  /// active on-ride drivers, and open accepted-minus-completed requests.
  static int resolveActiveOrdersCount(
    Map<String, dynamic> broker, {
    int? onRideDriverCount,
  }) {
    final int onRide =
        onRideDriverCount ?? (broker['onRideDriverCount'] as num?)?.toInt() ?? 0;
    final dynamic explicit = broker['activeOrdersCount'] ??
        broker['active_orders_count'] ??
        broker['active_orders'] ??
        broker['activeOrders'];
    if (explicit is num) {
      final int val = explicit.toInt().clamp(0, 9999);
      return onRide > val ? onRide : val;
    }
    final int accepted = (broker['accepted_requests'] as num?)?.toInt() ?? 0;
    final int completed = (broker['completed_requests'] as num?)?.toInt() ?? 0;
    final int diff = (accepted - completed).clamp(0, 9999);
    return onRide > diff ? onRide : diff;
  }

  /// Resolves a broker's actual completed orders count from Firestore counters
  /// and live completed Orders stream.
  static int resolveCompletedOrdersCount(
    Map<String, dynamic> broker, {
    int? liveCompletedFromOrders,
  }) {
    final int liveOrders = liveCompletedFromOrders ?? 0;
    final List<int> docCandidates = [
      (broker['completedOrdersCount'] as num?)?.toInt() ?? 0,
      (broker['completed_requests'] as num?)?.toInt() ?? 0,
      (broker['total_orders_completed'] as num?)?.toInt() ?? 0,
      (broker['completedRequests'] as num?)?.toInt() ?? 0,
      (broker['completed_orders'] as num?)?.toInt() ?? 0,
    ];
    final int docMax = docCandidates.reduce((a, b) => a > b ? a : b);
    return (liveOrders > docMax ? liveOrders : docMax).clamp(0, 999999);
  }

  /// Helper to check if a broker account is active (not blocked/suspended/unverified) and online
  static bool isBrokerOnline(Map<String, dynamic> brokerData) {
    final accountStatus =
        (brokerData['status'] ?? 'active').toString().toLowerCase().trim();
    if (accountStatus == 'blocked' ||
        accountStatus == 'suspended' ||
        accountStatus == 'inactive' ||
        accountStatus == 'offline' ||
        accountStatus == 'deleted' ||
        accountStatus == 'pending' ||
        accountStatus == 'unverified' ||
        accountStatus == 'waiting_for_email_verification') {
      return false;
    }

    if (brokerData['email_verified'] == false) {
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

  static DateTime? _latestHeartbeatTimestamp(Map<String, dynamic> driverData) {
    DateTime? best;
    for (final raw in [
      driverData['last_heartbeat'],
      driverData['last_seen'],
      driverData['last_location_update'],
    ]) {
      final parsed = _parseDriverTimestamp(raw);
      if (parsed != null && (best == null || parsed.isAfter(best))) {
        best = parsed;
      }
    }
    return best;
  }

  /// Strictly verifies that a driver matches the required vehicle type AND is
  /// genuinely online, available, has valid non-zero GPS coordinates, and a fresh heartbeat.
  static bool isDriverStrictlyOnlineAndLocated(
    Map<String, dynamic> driverData,
    String requiredVehicleType, {
    DateTime? now,
  }) {
    if (!isDriverVehicleMatch(driverData, requiredVehicleType)) {
      return false;
    }
    if (!isDriverEligible(driverData, requiredVehicleType)) {
      return false;
    }
    if (driverData['manual_offline'] == true) {
      return false;
    }
    if (driverData['truck_details_completed'] == false &&
        driverData['onboarding_completed'] == false) {
      return false;
    }

    final avail = (driverData['availability_status'] ??
            driverData['availabilityStatus'] ??
            '')
        .toString()
        .toLowerCase()
        .trim();
    if (avail != 'online') {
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

    final DateTime? latestHeartbeat = _latestHeartbeatTimestamp(driverData);

    // Must have an active, fresh presence heartbeat within 120 seconds
    if (latestHeartbeat == null) {
      return false;
    }
    final DateTime refNow = now ?? DateTime.now();
    final int ageSeconds = refNow.difference(latestHeartbeat).inSeconds.abs();
    if (ageSeconds > 120) {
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

        final bool isStrictlyOnline =
            isDriverStrictlyOnlineAndLocated(driverData, '');
        final DateTime? latestHb = _latestHeartbeatTimestamp(driverData);
        final bool isFreshOnline = driverData['manual_offline'] != true &&
            avail == 'online' &&
            latestHb != null &&
            DateTime.now().difference(latestHb).inSeconds.abs() <= 120;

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

  /// Pure classification helper used both by live streams and unit tests.
  /// Strictly separates Online Eligible Brokers (online broker + >=1 matching online available driver)
  /// from Offline Eligible Brokers (active broker + >=1 matching driver in network, currently offline/unavailable).
  /// Brokers with ZERO drivers matching [requiredVehicleType] are excluded from BOTH lists.
  static Map<String, List<Map<String, dynamic>>> classifyAndSortBrokers({
    required List<Map<String, dynamic>> rawBrokers,
    required Map<String, List<Map<String, dynamic>>> driversByBroker,
    required String requiredVehicleType,
    double? pickupLat,
    double? pickupLng,
    DateTime? now,
  }) {
    final List<Map<String, dynamic>> onlineList = [];
    final List<Map<String, dynamic>> offlineList = [];

    for (final broker in rawBrokers) {
      final st =
          (broker['status'] ?? 'active').toString().toLowerCase().trim();
      if (st == 'blocked' ||
          st == 'suspended' ||
          st == 'deleted' ||
          st == 'pending' ||
          st == 'unverified' ||
          st == 'waiting_for_email_verification') {
        continue;
      }
      if (broker['email_verified'] == false) continue;

      final String brokerId =
          (broker['brokerId'] ?? broker['uid'] ?? broker['id'] ?? '').toString();
      if (brokerId.isEmpty) continue;

      final List<Map<String, dynamic>> brokerDrivers = [];
      int totalDriverCount = 0;
      int onlineDriverCount = 0;
      int offlineDriverCount = 0;
      int availableDriverCount = 0;
      int onRideDriverCount = 0;
      int matchingCount = 0;
      int onlineMatchingCount = 0;
      int matchingOnRideCount = 0;
      final Set<String> vehicleTypes = {};

      for (final d in driversByBroker[brokerId] ?? const <Map<String, dynamic>>[]) {
        final String linkedBroker =
            (d['broker_id'] ?? d['brokerId'] ?? '').toString().trim();
        if (linkedBroker.isNotEmpty && linkedBroker != brokerId) continue;

        final String dStatus =
            (d['status'] ?? 'active').toString().toLowerCase().trim();
        if (dStatus == 'blocked' ||
            dStatus == 'suspended' ||
            dStatus == 'deleted') {
          continue;
        }
        brokerDrivers.add(d);
        totalDriverCount++;

        final String vType = (d['vehicle_type'] ??
                d['vehicleType'] ??
                d['truck_type'] ??
                d['truckType'] ??
                '')
            .toString()
            .trim();
        if (vType.isNotEmpty) vehicleTypes.add(vType);

        final String avail = (d['availability_status'] ?? '')
            .toString()
            .toLowerCase()
            .trim();
        final bool isOnRide = avail == 'on_ride' ||
            avail == 'onride' ||
            avail == 'on_trip' ||
            avail == 'ontrip' ||
            avail == 'busy' ||
            d['has_active_ride'] == true ||
            (d['current_order_id'] ?? '').toString().trim().isNotEmpty;
        if (isOnRide) onRideDriverCount++;

        final bool isStrictlyOnline =
            isDriverStrictlyOnlineAndLocated(d, requiredVehicleType, now: now);
        final bool isOnlineAnyVehicle =
            isDriverStrictlyOnlineAndLocated(d, '', now: now);
        if (isOnlineAnyVehicle) {
          onlineDriverCount++;
          if (!isOnRide &&
              d['vehicle_available'] != false &&
              d['is_available'] != false) {
            availableDriverCount++;
          }
        } else {
          offlineDriverCount++;
        }

        if (isDriverVehicleMatch(d, requiredVehicleType)) {
          matchingCount++;
          if (isOnRide) {
            matchingOnRideCount++;
          }
          if (isStrictlyOnline) {
            onlineMatchingCount++;
          }
        }
      }

      double? nearestDistanceKm;
      if (DistanceEtaHelper.isValidCoordinatePair(pickupLat, pickupLng)) {
        for (final d in brokerDrivers) {
          if (!isDriverStrictlyOnlineAndLocated(d, requiredVehicleType, now: now)) {
            continue;
          }
          final lat = _parseCoord(
            d['driver_latitude'] ?? d['latitude'] ?? d['lat'],
          );
          final lng = _parseCoord(
            d['driver_longitude'] ?? d['longitude'] ?? d['lng'],
          );
          final km = DistanceEtaHelper.distanceKm(
            fromLat: pickupLat,
            fromLng: pickupLng,
            toLat: lat,
            toLng: lng,
          );
          if (km != null &&
              (nearestDistanceKm == null || km < nearestDistanceKm)) {
            nearestDistanceKm = km;
          }
        }
      }

      final bool brokerPresenceOnline = isBrokerOnline(broker);
      final bool isOnlineEligible =
          brokerPresenceOnline && onlineMatchingCount > 0;

      // Skip brokers who do NOT have even a single matching-vehicle driver in their network
      if (!isOnlineEligible && matchingCount == 0) {
        continue;
      }

      final int liveActiveOrders = resolveActiveOrdersCount(
        broker,
        onRideDriverCount: onRideDriverCount,
      );
      final int completedOrders = resolveCompletedOrdersCount(broker);
      final bool hasMatchingOnRideDriver = matchingOnRideCount > 0;
      final String offlineStatusLabel =
          hasMatchingOnRideDriver ? 'On Ride' : 'Offline';
      final String brokerLocation = resolveBrokerLocation(broker);
      final bool brokerVerified = isBrokerVerified(broker);

      final enrichedBroker = {
        ...broker,
        'matched_vehicle_type': requiredVehicleType,
        'totalDriverCount': totalDriverCount,
        'onlineDriverCount': onlineDriverCount,
        'offlineDriverCount': offlineDriverCount,
        'availableDriverCount': availableDriverCount,
        'onRideDriverCount': onRideDriverCount,
        'activeOrdersCount': liveActiveOrders,
        'completedOrdersCount': completedOrders,
        'matchingOnRideDriverCount': matchingOnRideCount,
        'hasMatchingOnRideDriver': hasMatchingOnRideDriver,
        'offlineStatusLabel': offlineStatusLabel,
        'brokerLocation': brokerLocation,
        'isVerified': brokerVerified,
        'driverVehicleTypes': vehicleTypes.toList(),
        'matchingDriverCount': matchingCount,
        'onlineMatchingDriverCount': onlineMatchingCount,
        'nearestDriverDistanceKm': nearestDistanceKm,
        'broker_presence_online': brokerPresenceOnline,
        'is_online': isOnlineEligible,
      };

      if (isOnlineEligible) {
        onlineList.add(enrichedBroker);
      } else {
        offlineList.add(enrichedBroker);
      }
    }

    int compareOnline(Map<String, dynamic> a, Map<String, dynamic> b) {
      final int cntA = (a['onlineMatchingDriverCount'] as num?)?.toInt() ?? 0;
      final int cntB = (b['onlineMatchingDriverCount'] as num?)?.toInt() ?? 0;
      if (cntA != cntB) return cntB.compareTo(cntA);

      final double distA =
          (a['nearestDriverDistanceKm'] as num?)?.toDouble() ?? double.infinity;
      final double distB =
          (b['nearestDriverDistanceKm'] as num?)?.toDouble() ?? double.infinity;
      if (distA != distB) return distA.compareTo(distB);

      final double ratA = (a['rating'] as num?)?.toDouble() ?? 0.0;
      final double ratB = (b['rating'] as num?)?.toDouble() ?? 0.0;
      if (ratA != ratB) return ratB.compareTo(ratA);

      final double compA = (a['completion_rate'] as num?)?.toDouble() ?? 0.0;
      final double compB = (b['completion_rate'] as num?)?.toDouble() ?? 0.0;
      if (compA != compB) return compB.compareTo(compA);

      final double cancA = (a['cancellation_rate'] as num?)?.toDouble() ?? 0.0;
      final double cancB = (b['cancellation_rate'] as num?)?.toDouble() ?? 0.0;
      if (cancA != cancB) return cancA.compareTo(cancB);

      final String nameA =
          (a['companyName'] ?? a['name'] ?? '').toString().toLowerCase();
      final String nameB =
          (b['companyName'] ?? b['name'] ?? '').toString().toLowerCase();
      return nameA.compareTo(nameB);
    }

    onlineList.sort(compareOnline);
    offlineList.sort((a, b) {
      final String nameA =
          (a['companyName'] ?? a['name'] ?? '').toString().toLowerCase();
      final String nameB =
          (b['companyName'] ?? b['name'] ?? '').toString().toLowerCase();
      return nameA.compareTo(nameB);
    });

    return {'online': onlineList, 'offline': offlineList};
  }

  void _scheduleEligibilityEvaluation() {
    if (isClosed || !_hasLoadedBrokersSnapshot || !_hasLoadedDriversSnapshot) {
      return;
    }
    _debounceTimer?.cancel();
    _debounceTimer = Timer(const Duration(milliseconds: 220), () async {
      await _evaluateAndEmitEligibleBrokers();
    });
  }

  Future<void> _evaluateAndEmitEligibleBrokers() async {
    if (isClosed) return;
    final String targetVehicle = _activeVehicleTypeFilter ?? '';
    if (targetVehicle.isEmpty) return;

    final Map<String, List<Map<String, dynamic>>> driversByBroker = {};
    final Set<String> activeRootBrokerDrivers = {};

    // Index authoritative root /Driver docs by their linked broker_id/brokerId
    for (final entry in _latestDriverDocsById.entries) {
      final d = entry.value;
      final String bId =
          (d['broker_id'] ?? d['brokerId'] ?? '').toString().trim();
      if (bId.isNotEmpty) {
        activeRootBrokerDrivers.add("${bId}_${entry.key}");
        driversByBroker.putIfAbsent(bId, () => []).add(d);
      }
    }

    // Merge DriverNetwork baseline for any entries not overridden/unlinked in root /Driver
    await Future.wait(_latestBrokerDocs.map((broker) async {
      final String bId =
          (broker['brokerId'] ?? broker['uid'] ?? broker['id'] ?? '').toString();
      if (bId.isEmpty) return;
      try {
        final netSnap = await _firestore
            .collection("Broker")
            .doc(bId)
            .collection("DriverNetwork")
            .get();
        for (final doc in netSnap.docs) {
          final String dId = doc.id;
          // If root /Driver exists, check if it left this broker
          if (_latestDriverDocsById.containsKey(dId)) {
            if (!activeRootBrokerDrivers.contains("${bId}_$dId")) {
              continue; // Driver moved away or unlinked from this broker
            }
            // Merge DriverNetwork baseline underneath root /Driver doc
            final merged = {
              ...doc.data(),
              ..._latestDriverDocsById[dId]!,
              'id': dId,
            };
            final list = driversByBroker[bId]!;
            final idx = list.indexWhere((x) => x['id'] == dId);
            if (idx != -1) list[idx] = merged;
          }
        }
      } catch (_) {}
    }));

    if (isClosed) return;

    final grouped = classifyAndSortBrokers(
      rawBrokers: _latestBrokerDocs.map((b) {
        final id = (b['brokerId'] ?? b['uid'] ?? b['id'] ?? '').toString();
        final liveCnt = _completedOrderCountsByBroker[id];
        if (liveCnt == null) return b;
        return {
          ...b,
          'completedOrdersCount': resolveCompletedOrdersCount(
            b,
            liveCompletedFromOrders: liveCnt,
          ),
        };
      }).toList(),
      driversByBroker: driversByBroker,
      requiredVehicleType: targetVehicle,
      pickupLat: _activePickupLat,
      pickupLng: _activePickupLng,
    );

    brokers = grouped['online']!;
    offlineBrokers = grouped['offline']!;
    emit(GetBrokerLoadedState(
      brokers: brokers,
      offlineBrokers: offlineBrokers,
    ));
  }

  /// Fetches and listens in real time to BOTH /Broker and /Driver collections,
  /// updating immediately when Driver availability, GPS, or Broker status changes.
  void listenToEligibleBrokers(
    String requiredVehicleType, {
    double? pickupLat,
    double? pickupLng,
  }) {
    try {
      if (isClosed) return;
      _activeVehicleTypeFilter = requiredVehicleType.trim();
      _activePickupLat = pickupLat;
      _activePickupLng = pickupLng;
      _hasLoadedBrokersSnapshot = false;
      _hasLoadedDriversSnapshot = false;
      emit(GetBrokerLoadingState());

      _brokerSubscription?.cancel();
      _driverSubscription?.cancel();
      _completedOrdersSubscription?.cancel();
      _heartbeatRefreshTimer?.cancel();

      _completedOrdersSubscription = _firestore
          .collection("Orders")
          .where("status", whereIn: const ["completed", "delivered"])
          .snapshots()
          .listen(
        (snapshot) {
          if (isClosed) return;
          final Map<String, int> nextCounts = {};
          final Set<String> seenOrderIds = {};
          for (final doc in snapshot.docs) {
            if (!seenOrderIds.add(doc.id)) continue;
            final data = doc.data();
            final String bId =
                (data['broker_id'] ?? data['brokerId'] ?? '').toString().trim();
            if (bId.isNotEmpty) {
              nextCounts[bId] = (nextCounts[bId] ?? 0) + 1;
            }
          }
          _completedOrderCountsByBroker = nextCounts;
          _scheduleEligibilityEvaluation();
        },
        onError: (_) {},
      );

      _brokerSubscription =
          _firestore.collection("Broker").snapshots().listen(
        (snapshot) {
          if (isClosed) return;
          _latestBrokerDocs = snapshot.docs.map((doc) {
            return {
              "id": doc.id,
              "brokerId": doc.id,
              "uid": doc.id,
              ...doc.data(),
            };
          }).toList();
          _hasLoadedBrokersSnapshot = true;
          _scheduleEligibilityEvaluation();
        },
        onError: (e, stack) {
          AppLogger.error(
              "Broker stream error", e, stack, "GetBrokerCubit");
          if (!isClosed) emit(GetBrokerErrorState(e.toString()));
        },
      );

      _driverSubscription =
          _firestore.collection("Driver").snapshots().listen(
        (snapshot) {
          if (isClosed) return;
          final Map<String, Map<String, dynamic>> nextMap = {};
          for (final doc in snapshot.docs) {
            nextMap[doc.id] = {
              "id": doc.id,
              "driver_id": doc.id,
              ...doc.data(),
            };
          }
          _latestDriverDocsById = nextMap;
          _hasLoadedDriversSnapshot = true;
          _scheduleEligibilityEvaluation();
        },
        onError: (e, stack) {
          AppLogger.error(
              "Driver stream error", e, stack, "GetBrokerCubit");
        },
      );

      // Re-evaluate periodically so stale driver heartbeats (> 120s) expire smoothly
      _heartbeatRefreshTimer = Timer.periodic(
        const Duration(seconds: 25),
        (_) {
          if (!isClosed &&
              _hasLoadedBrokersSnapshot &&
              _hasLoadedDriversSnapshot) {
            unawaited(_evaluateAndEmitEligibleBrokers());
          }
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
      _driverSubscription?.cancel();
      _completedOrdersSubscription?.cancel();
      _heartbeatRefreshTimer?.cancel();
      _completedOrdersSubscription = _firestore
          .collection("Orders")
          .where("status", whereIn: const ["completed", "delivered"])
          .snapshots()
          .listen(
        (snapshot) {
          if (isClosed) return;
          final Map<String, int> nextCounts = {};
          final Set<String> seenOrderIds = {};
          for (final doc in snapshot.docs) {
            if (!seenOrderIds.add(doc.id)) continue;
            final data = doc.data();
            final String bId =
                (data['broker_id'] ?? data['brokerId'] ?? '').toString().trim();
            if (bId.isNotEmpty) {
              nextCounts[bId] = (nextCounts[bId] ?? 0) + 1;
            }
          }
          _completedOrderCountsByBroker = nextCounts;
          if (_latestBrokerDocs.isNotEmpty) {
            brokers = _latestBrokerDocs
                .map((raw) {
                  final id = (raw['brokerId'] ?? raw['id'] ?? '').toString();
                  return {
                    ...raw,
                    'activeOrdersCount': resolveActiveOrdersCount(raw),
                    'completedOrdersCount': resolveCompletedOrdersCount(
                      raw,
                      liveCompletedFromOrders: _completedOrderCountsByBroker[id],
                    ),
                    'brokerLocation': resolveBrokerLocation(raw),
                    'isVerified': isBrokerVerified(raw),
                  };
                })
                .where((b) {
                  final st = (b['status'] ?? 'active').toString().toLowerCase();
                  return st != 'blocked' && st != 'suspended';
                })
                .toList();
            emit(GetBrokerLoadedState(brokers: brokers, offlineBrokers: const []));
          }
        },
        onError: (_) {},
      );
      _brokerSubscription =
          _firestore.collection("Broker").snapshots().listen(
        (snapshot) {
          if (isClosed) return;
          _latestBrokerDocs = snapshot.docs.map((doc) {
            return {
              "id": doc.id,
              "brokerId": doc.id,
              "uid": doc.id,
              ...doc.data(),
            };
          }).toList();

          brokers = _latestBrokerDocs
              .map((raw) {
                final id = (raw['brokerId'] ?? raw['id'] ?? '').toString();
                return {
                  ...raw,
                  'activeOrdersCount': resolveActiveOrdersCount(raw),
                  'completedOrdersCount': resolveCompletedOrdersCount(
                    raw,
                    liveCompletedFromOrders: _completedOrderCountsByBroker[id],
                  ),
                  'brokerLocation': resolveBrokerLocation(raw),
                  'isVerified': isBrokerVerified(raw),
                };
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
    _heartbeatRefreshTimer?.cancel();
    _brokerSubscription?.cancel();
    _driverSubscription?.cancel();
    _completedOrdersSubscription?.cancel();
    _brokerSubscription = null;
    _driverSubscription = null;
    _completedOrdersSubscription = null;
    _heartbeatRefreshTimer = null;
    brokers.clear();
    offlineBrokers.clear();
    selectedBroker.clear();
    _latestBrokerDocs = const [];
    _latestDriverDocsById = const {};
    _completedOrderCountsByBroker = const {};
    _hasLoadedBrokersSnapshot = false;
    _hasLoadedDriversSnapshot = false;
    _activeVehicleTypeFilter = null;
    _activePickupLat = null;
    _activePickupLng = null;
    if (!isClosed) emit(GetBrokerInitialState());
  }

  @override
  Future<void> close() {
    _debounceTimer?.cancel();
    _heartbeatRefreshTimer?.cancel();
    _brokerSubscription?.cancel();
    _driverSubscription?.cancel();
    _completedOrdersSubscription?.cancel();
    return super.close();
  }
}
