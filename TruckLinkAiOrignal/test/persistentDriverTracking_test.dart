import 'dart:async';
import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:trucklinkai_orignal/Features/Broker%20Module/bloc/brokerDriverNetworkBloc/brokerDriverNetworkCubit.dart';
import 'package:trucklinkai_orignal/Features/Driver%20Module/Models/driverModel.dart';
import 'package:trucklinkai_orignal/Features/Driver%20Module/Services/driverLocationService.dart';
import 'package:trucklinkai_orignal/Features/Driver%20Module/bloc/driverLocationBloc/driverLocationCubit.dart';
import 'package:trucklinkai_orignal/Features/User%20Module/bloc/getBrokerBloc/getBrokerCubit.dart';

Position _pos(double lat, double lng, {DateTime? ts}) => Position(
      latitude: lat,
      longitude: lng,
      timestamp: ts ?? DateTime.now(),
      accuracy: 8.0,
      altitude: 0.0,
      altitudeAccuracy: 0.0,
      heading: 0.0,
      headingAccuracy: 0.0,
      speed: 12.0,
      speedAccuracy: 1.0,
    );

void main() {
  group('Persistent Background Driver Online Status & 2s Tracking', () {
    late DriverLocationService service;

    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      service = DriverLocationService();
      await service.resetForTesting();
    });

    tearDown(() async {
      await service.resetForTesting();
    });

    test(
      'Driver Online persists across UI cubit disposal, navigation, and app pause; Broker still receives updated GPS',
      () async {
        final StreamController<Position> streamCtrl =
            StreamController<Position>.broadcast();
        int streamCreateCount = 0;
        final List<Map<String, dynamic>> driverWrites = [];
        final List<Map<String, dynamic>> networkWrites = [];

        service.configureForTesting(
          // These tests check persistence, not cadence: use a 2 s interval.
          rideUpdateIntervalOverride: const Duration(seconds: 2),
          idleUpdateIntervalOverride: const Duration(seconds: 2),
          authUidProvider: () => 'drv_1',
          serviceEnabledProvider: () async => true,
          checkPermissionProvider: () async => LocationPermission.always,
          getCurrentPositionProvider: () async => _pos(33.6844, 73.0479),
          positionStreamProvider: (_) {
            streamCreateCount++;
            return streamCtrl.stream;
          },
          onWriteDriverDoc: (uid, payload) async {
            expect(uid, 'drv_1');
            driverWrites.add(payload);
          },
          onWriteDriverNetworkDoc: (uid, brokerId, payload) async {
            expect(brokerId, 'brk_1');
            networkWrites.add(payload);
          },
        );

        // 1. Driver opens module & turns ON Online availability
        final firstUiCubit = DriverLocationCubit(locationService: service);
        final started = await firstUiCubit.startTracking(
          uid: 'drv_1',
          brokerId: 'brk_1',
          isOnline: true,
        );
        expect(started, isTrue);
        expect(service.isOnlinePresenceActive, isTrue);
        expect(service.hasActivePositionSubscription, isTrue);
        expect(service.hasActiveHeartbeatTimer, isTrue);
        expect(streamCreateCount, 1);
        expect(driverWrites.last['is_online'], isTrue);
        expect(driverWrites.last['tracking_enabled'], isTrue);
        expect(driverWrites.last['availability_status'], 'online');
        expect(driverWrites.last['driver_latitude'], 33.6844);
        expect(driverWrites.last['driver_longitude'], 73.0479);

        // 2. User minimizes app / navigates away from Driver screen & closes UI cubit
        firstUiCubit.pauseTracking(isManual: false);
        await firstUiCubit.close();

        expect(service.isOnlinePresenceActive, isTrue);
        expect(service.hasActivePositionSubscription, isTrue);
        expect(service.hasActiveHeartbeatTimer, isTrue);
        // Must NEVER have written offline!
        expect(
          driverWrites.any((w) => w['availability_status'] == 'offline'),
          isFalse,
        );

        // 3. While in another module, Driver moves & stream pushes updated GPS.
        // Writes are throttled, so the new fix reaches Firestore by the next
        // push slot at the latest (one interval).
        await Future<void>.delayed(const Duration(milliseconds: 2100));
        streamCtrl.add(_pos(33.7100, 73.0650));
        await Future<void>.delayed(const Duration(milliseconds: 2100));

        expect(driverWrites.last['driver_latitude'], 33.7100);
        expect(driverWrites.last['driver_longitude'], 73.0650);
        expect(networkWrites.last['driver_latitude'], 33.7100);
        expect(networkWrites.last['driver_longitude'], 73.0650);

        // 4. Driver returns to Driver Module -> new UI cubit syncs cleanly without recreating stream
        final returnedUiCubit = DriverLocationCubit(locationService: service);
        returnedUiCubit.syncFromService();
        returnedUiCubit.seedFromDriver(
          uid: 'drv_1',
          brokerId: 'brk_1',
          isOnline: true,
          trackingEnabled: true,
          availabilityStatus: 'online',
          latitude: 33.7100,
          longitude: 73.0650,
        );
        await Future<void>.delayed(const Duration(milliseconds: 20));

        expect(returnedUiCubit.state.isTracking, isTrue);
        expect(returnedUiCubit.state.latitude, 33.7100);
        expect(returnedUiCubit.state.longitude, 73.0650);
        expect(streamCreateCount, 1); // No duplicate stream created!

        await returnedUiCubit.close();
        await streamCtrl.close();
      },
    );

    test(
      'Temporary GPS unavailability keeps Driver Online, preserves last valid coordinates, and retries heartbeat',
      () async {
        bool gpsShouldFail = false;
        final List<Map<String, dynamic>> writes = [];

        service.configureForTesting(
          // These tests check persistence, not cadence: use a 2 s interval.
          rideUpdateIntervalOverride: const Duration(seconds: 2),
          idleUpdateIntervalOverride: const Duration(seconds: 2),
          authUidProvider: () => 'drv_2',
          serviceEnabledProvider: () async => true,
          checkPermissionProvider: () async => LocationPermission.whileInUse,
          getCurrentPositionProvider: () async {
            if (gpsShouldFail) {
              throw TimeoutException('Signal lost indoors');
            }
            return _pos(31.5204, 74.3587);
          },
          onWriteDriverDoc: (_, payload) async => writes.add(payload),
          skipPlatformStream: true,
        );

        final ok = await service.startOnlinePresence(
          driverId: 'drv_2',
          brokerId: 'brk_2',
        );
        expect(ok, isTrue);
        expect(writes.last['driver_latitude'], 31.5204);
        expect(writes.last['driver_longitude'], 74.3587);
        expect(writes.last['gps_status'], 'active');

        // GPS signal temporarily drops -> 2s heartbeat still sends Online + preserves coords
        gpsShouldFail = true;
        await Future<void>.delayed(const Duration(milliseconds: 2250));

        expect(service.isOnlinePresenceActive, isTrue);
        expect(writes.last['is_online'], isTrue);
        expect(writes.last['availability_status'], 'online');
        expect(writes.last['gps_status'], 'temporarily_unavailable');
        expect(writes.last['driver_latitude'], 31.5204);
        expect(writes.last['driver_longitude'], 74.3587);
      },
    );

    test(
      'Manual Offline, Active Ride completion persistence, Logout cleanup, and Permission Denial work cleanly',
      () async {
        final List<Map<String, dynamic>> writes = [];
        LocationPermission mockPerm = LocationPermission.denied;

        service.configureForTesting(
          // These tests check persistence, not cadence: use a 2 s interval.
          rideUpdateIntervalOverride: const Duration(seconds: 2),
          idleUpdateIntervalOverride: const Duration(seconds: 2),
          authUidProvider: () => 'drv_3',
          serviceEnabledProvider: () async => true,
          checkPermissionProvider: () async => mockPerm,
          requestPermissionProvider: () async => mockPerm,
          getCurrentPositionProvider: () async => _pos(24.8607, 67.0011),
          onWriteDriverDoc: (_, payload) async => writes.add(payload),
          skipPlatformStream: true,
        );

        // Permission denied gracefully blocks going Online
        final deniedStart = await service.startOnlinePresence(
          driverId: 'drv_3',
          brokerId: 'brk_3',
        );
        expect(deniedStart, isFalse);
        expect(service.isOnlinePresenceActive, isFalse);
        expect(service.currentSnapshot.gpsStatus, 'permission_denied');

        // Grant permission -> Start Online -> Start Ride -> Complete Ride (stays Online!)
        mockPerm = LocationPermission.always;
        expect(
          await service.startOnlinePresence(driverId: 'drv_3', brokerId: 'brk_3'),
          isTrue,
        );
        expect(
          await service.startTracking(
            orderId: 'ord_99',
            driverId: 'drv_3',
            brokerId: 'brk_3',
            userUid: 'usr_1',
            orderNo: 'TL-99',
          ),
          isTrue,
        );
        expect(service.isRideTracking, isTrue);
        expect(writes.last['availability_status'], 'on_ride');

        await service.stopRideTrackingOnly(keepOnline: true);
        expect(service.isRideTracking, isFalse);
        expect(service.isOnlinePresenceActive, isTrue);
        expect(writes.last['availability_status'], 'online');

        // Manual Offline stops tracking & writes manual_offline=true, tracking_enabled=false
        await service.stopOnlinePresence(isManual: true);
        expect(service.isOnlinePresenceActive, isFalse);
        expect(service.hasActiveHeartbeatTimer, isFalse);
        expect(writes.last['availability_status'], 'offline');
        expect(writes.last['is_online'], isFalse);
        expect(writes.last['tracking_enabled'], isFalse);
        expect(writes.last['manual_offline'], isTrue);
        expect(
          await service.hasPersistedTrackingEnabledFor('drv_3'),
          isFalse,
        );

        // Restart Online then Logout -> stops service & writes offline
        expect(
          await service.startOnlinePresence(driverId: 'drv_3', brokerId: 'brk_3'),
          isTrue,
        );
        await service.stopTracking(writeOfflineToFirestore: true);
        expect(service.isTracking, isFalse);
        expect(writes.last['availability_status'], 'offline');
        expect(writes.last['is_online'], isFalse);
      },
    );

    test('Broker & Shipper evaluatePresence / eligibility respect last_heartbeat & detect stale crashes', () {
      final now = DateTime(2026, 12, 8, 21, 30, 0);
      final freshHb = now.subtract(const Duration(seconds: 3));
      final oldLoc = now.subtract(const Duration(seconds: 150));

      // Fresh last_heartbeat keeps Driver Online even if GPS fix momentarily lagged >120s
      final driverTempNoGps = {
        'status': 'active',
        'email_verified': true,
        'truck_details_completed': true,
        'vehicle_type': 'Truck',
        'vehicle_number': 'LHR-999',
        'availability_status': 'online',
        'is_online': true,
        'manual_offline': false,
        'vehicle_available': true,
        'driver_latitude': 31.5204,
        'driver_longitude': 74.3587,
        'last_heartbeat': freshHb,
        'last_location_update': oldLoc,
        'gps_status': 'temporarily_unavailable',
      };

      final brokerEval = BrokerDriverNetworkCubit.evaluatePresence(
        driverTempNoGps,
        now: now,
      );
      expect(brokerEval.isOnline, isTrue);
      expect(brokerEval.isAvailableForAssignment, isTrue);

      expect(
        GetBrokerCubit.isDriverStrictlyOnlineAndLocated(
          driverTempNoGps,
          'Truck',
          now: now,
        ),
        isTrue,
      );

      // Unexpected termination -> last_heartbeat older than 120s -> Broker marks Offline
      final crashedDriver = {
        ...driverTempNoGps,
        'last_heartbeat': now.subtract(const Duration(seconds: 140)),
      };
      expect(
        BrokerDriverNetworkCubit.evaluatePresence(crashedDriver, now: now).isOnline,
        isFalse,
      );
      expect(
        GetBrokerCubit.isDriverStrictlyOnlineAndLocated(
          crashedDriver,
          'Truck',
          now: now,
        ),
        isFalse,
      );
    });

    test('DriverModel parses tracking_enabled, is_online, last_heartbeat, and gps_status', () {
      final model = DriverModel.fromMap({
        'driver_id': 'd1',
        'name': 'Ali',
        'email': 'ali@example.com',
        'phone': '03001234567',
        'availability_status': 'online',
        'is_online': true,
        'tracking_enabled': true,
        'gps_status': 'temporarily_unavailable',
        'last_heartbeat': '2026-12-08T16:00:00Z',
        'vehicle_number': 'ABC-123',
        'vehicle_type': 'Truck',
        'truck_details_completed': true,
      });
      expect(model.isOnline, isTrue);
      expect(model.trackingEnabled, isTrue);
      expect(model.gpsStatus, 'temporarily_unavailable');
      expect(model.lastHeartbeat, isNotNull);
    });

    test(
      'Scoped per-UID tracking persistence isolates multi-tab sessions from sibling role logouts',
      () async {
        service.configureForTesting(
          // These tests check persistence, not cadence: use a 2 s interval.
          rideUpdateIntervalOverride: const Duration(seconds: 2),
          idleUpdateIntervalOverride: const Duration(seconds: 2),
          authUidProvider: () => 'drv_tab1',
          serviceEnabledProvider: () async => true,
          checkPermissionProvider: () async => LocationPermission.always,
          getCurrentPositionProvider: () async => _pos(33.6844, 73.0479),
          onWriteDriverDoc: (_, _) async {},
          skipPlatformStream: true,
        );

        final started = await service.startOnlinePresence(
          driverId: 'drv_tab1',
          brokerId: 'brk_1',
        );
        expect(started, isTrue);
        expect(await service.hasPersistedTrackingEnabledFor('drv_tab1'), isTrue);

        // Simulate a different UID (sibling tab) disabling/clearing its own state
        await service.restoreIfPersistedAndEligible(
          driverId: 'other_user_tab2',
          manualOffline: true,
          firestoreTrackingEnabled: false,
          availabilityStatus: 'offline',
        );

        // Tab 1 Driver must remain persisted as Online and active!
        expect(await service.hasPersistedTrackingEnabledFor('drv_tab1'), isTrue);
        expect(service.isOnlinePresenceActive, isTrue);

        // Explicit manual offline for drv_tab1 itself DOES clear drv_tab1's flag
        await service.stopOnlinePresence(isManual: true);
        expect(await service.hasPersistedTrackingEnabledFor('drv_tab1'), isFalse);
      },
    );
  });
}
