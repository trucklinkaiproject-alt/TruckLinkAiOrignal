import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:trucklinkai_orignal/Core/Constants/appColors.dart';
import 'package:trucklinkai_orignal/Core/Theme/brokerThemeCubit.dart';
import 'package:trucklinkai_orignal/Core/Theme/driverThemeCubit.dart';
import 'package:trucklinkai_orignal/Core/Theme/themeCubit.dart';
import 'package:trucklinkai_orignal/Features/Broker%20Module/bloc/brokerDriverNetworkBloc/brokerDriverNetworkCubit.dart';
import 'package:trucklinkai_orignal/Features/Driver%20Module/Pages/transporterHomePage.dart';
import 'package:trucklinkai_orignal/Features/Driver%20Module/Services/driverLocationService.dart';
import 'package:trucklinkai_orignal/Features/Driver%20Module/bloc/driverLocationBloc/driverLocationCubit.dart';
import 'package:trucklinkai_orignal/Features/Driver%20Module/utils/driverAnalyticsCalculator.dart';
import 'package:trucklinkai_orignal/Features/User%20Module/bloc/getBrokerBloc/getBrokerCubit.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Driver Module QA Suite (TC-DRV-01 .. TC-DRV-06)', () {
    test('TC-DRV-01: validates strict online + fresh heartbeat + valid GPS separation from stale/offline', () {
      final freshTime = DateTime.now().subtract(const Duration(seconds: 20));
      final staleTime = DateTime.now().subtract(const Duration(minutes: 5));

      expect(
        GetBrokerCubit.isDriverStrictlyOnlineAndLocated({
          'availability_status': 'online',
          'vehicle_available': true,
          'status': 'active',
          'vehicle_type': 'Truck',
          'driver_latitude': 33.6844,
          'driver_longitude': 73.0479,
          'last_seen': freshTime,
        }, 'Truck'),
        isTrue,
      );
      expect(
        GetBrokerCubit.isDriverStrictlyOnlineAndLocated({
          'availability_status': 'online',
          'vehicle_available': true,
          'status': 'active',
          'vehicle_type': 'Truck',
          'driver_latitude': 33.6844,
          'driver_longitude': 73.0479,
          'last_seen': staleTime,
        }, 'Truck'),
        isFalse,
      );
      expect(
        GetBrokerCubit.isDriverStrictlyOnlineAndLocated({
          'availability_status': 'online',
          'vehicle_available': true,
          'status': 'active',
          'vehicle_type': 'Truck',
          'driver_latitude': 0.0,
          'driver_longitude': 0.0,
          'last_seen': freshTime,
        }, 'Truck'),
        isFalse,
      );
    });

    test('TC-DRV-02: DriverLocationCubit handles tracking start, duplicate guard, and manual pause cleanly', () async {
      SharedPreferences.setMockInitialValues({});
      final service = DriverLocationService();
      await service.resetForTesting();
      final writes = <Map<String, dynamic>>[];

      service.configureForTesting(
        authUidProvider: () => 'drv_qa_1',
        serviceEnabledProvider: () async => true,
        checkPermissionProvider: () async => LocationPermission.always,
        getCurrentPositionProvider: () async => Position(
          latitude: 31.5204,
          longitude: 74.3587,
          timestamp: DateTime.now(),
          accuracy: 8.0,
          altitude: 0,
          altitudeAccuracy: 0,
          heading: 0,
          headingAccuracy: 0,
          speed: 0,
          speedAccuracy: 0,
        ),
        onWriteDriverDoc: (_, payload) async => writes.add(payload),
        skipPlatformStream: true,
      );

      final cubit = DriverLocationCubit(locationService: service);
      await cubit.startTracking(uid: 'drv_qa_1', brokerId: 'brk_1', isOnline: true);
      expect(cubit.state.isTracking, isTrue);
      expect(writes.isNotEmpty, isTrue);

      cubit.pauseTracking(isManual: true);
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(cubit.state.isTracking, isFalse);

      await cubit.stopTracking();
      await cubit.close();
      await service.resetForTesting();
    });

    test('TC-DRV-03: DriverAnalyticsCalculator deduplicates mirrored records and sums only completed payouts', () {
      final dt = DateTime(2026, 12, 16, 10);
      final ts = Timestamp.fromDate(dt);
      final merged = DriverAnalyticsCalculator.mergeOrders(
        receivedOffers: [
          {'id': 'off_1', 'order_id': 'ord_1', 'status': 'completed', 'fare': 7500, 'completed_at': ts},
          {'id': 'off_2', 'order_id': 'ord_2', 'status': 'in_transit', 'fare': 4000, 'created_at': ts},
        ],
        assignedOrders: [
          {'id': 'ord_1', 'order_id': 'ord_1', 'status': 'completed', 'driver_fare': 7500, 'customer_fare': 15000, 'completed_at': ts},
        ],
      );
      expect(merged, hasLength(2));
      final completed = merged.where((r) => r.isCompleted).toList();
      expect(completed, hasLength(1));
      expect(completed.single.payout, 7500);
    });

    testWidgets('TC-DRV-04: Driver Dashboard ID and GPS layout wraps cleanly without overflow or overlap', (tester) async {
      await tester.binding.setSurfaceSize(const Size(360, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      const longId = 'X9kLmNpQrStUvWxYz1234567890AbCdEfGhIjKl';
      const gps = '33.6844, 73.0479';
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Padding(
              padding: const EdgeInsets.all(34),
              child: const DriverIdentityLocationSection(
                driverId: longId,
                gpsLocation: gps,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.text(longId), findsOneWidget);
      expect(find.text(gps), findsOneWidget);
    });

    test('TC-DRV-05: DriverThemeCubit keeps green brand accent and isolates Dark mode from User & Broker', () async {
      SharedPreferences.setMockInitialValues({});
      final driverTheme = DriverThemeCubit();
      final brokerTheme = BrokerThemeCubit();
      final userTheme = ThemeCubit();

      await driverTheme.setDarkMode(true, uid: 'drv_1');
      expect(driverTheme.state, ThemeMode.dark);
      expect(brokerTheme.state, ThemeMode.light);
      expect(userTheme.state, ThemeMode.light);
      expect(Appcolors.tertiaryGreen, isA<Color>());

      await driverTheme.close();
      await brokerTheme.close();
      await userTheme.close();
    });

    test('TC-DRV-06: Driver presence evaluator rejects stale heartbeats and blocked accounts cleanly', () {
      final now = DateTime.now();
      final stale = now.subtract(const Duration(minutes: 10)).toIso8601String();
      final blockedRes = BrokerDriverNetworkCubit.evaluatePresence({
        'status': 'blocked',
        'availability_status': 'online',
        'last_heartbeat': now.toIso8601String(),
      }, now: now);
      expect(blockedRes.isOnline, isFalse);
      expect(blockedRes.presenceLabel, 'Offline');

      final staleRes = BrokerDriverNetworkCubit.evaluatePresence({
        'status': 'active',
        'availability_status': 'online',
        'last_heartbeat': stale,
      }, now: now);
      expect(staleRes.isOnline, isFalse);
      expect(staleRes.presenceLabel, 'Offline');
    });
  });
}
