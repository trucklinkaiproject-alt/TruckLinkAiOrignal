import 'dart:math';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:trucklinkai_orignal/Core/Services/brokerStatsService.dart';
import 'package:trucklinkai_orignal/Core/Services/pendingOrderSyncService.dart';
import 'package:trucklinkai_orignal/Core/Theme/brokerThemeCubit.dart';
import 'package:trucklinkai_orignal/Core/Theme/driverThemeCubit.dart';
import 'package:trucklinkai_orignal/Core/Theme/themeCubit.dart';
import 'package:trucklinkai_orignal/Core/Utils/distanceEtaHelper.dart';
import 'package:trucklinkai_orignal/Features/User%20Module/bloc/getBrokerBloc/getBrokerCubit.dart';

class _InMemPendingStore implements PendingOrderStore {
  final Map<String, List<Map<String, dynamic>>> store = {};
  @override
  Future<List<PendingOrderOperation>> load(String uid) async => (store[uid] ?? [])
      .map((e) => PendingOrderOperation.fromJson(Map<String, dynamic>.from(e)))
      .toList();

  @override
  Future<void> save(String uid, List<PendingOrderOperation> ops) async =>
      store[uid] = ops.map((o) => o.toJson()).toList();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Broker Module QA Suite (TC-BRK-01 .. TC-BRK-06)', () {
    test('TC-BRK-01: enforces strict broker online status & exact driver vehicle eligibility', () {
      expect(GetBrokerCubit.isBrokerOnline({'status': 'online'}), isTrue);
      expect(GetBrokerCubit.isBrokerOnline({'status': 'offline'}), isFalse);
      expect(GetBrokerCubit.isBrokerOnline({'status': 'blocked'}), isFalse);

      final now = DateTime.now().toIso8601String();
      expect(
        GetBrokerCubit.isDriverEligible({
          'availability_status': 'online',
          'vehicle_available': true,
          'status': 'active',
          'vehicle_type': 'Truck',
          'driver_latitude': 31.5204,
          'driver_longitude': 74.3587,
          'last_heartbeat': now,
        }, 'Truck'),
        isTrue,
      );
      expect(
        GetBrokerCubit.isDriverEligible({
          'availability_status': 'on_ride',
          'vehicle_available': false,
          'status': 'active',
          'vehicle_type': 'Truck',
          'driver_latitude': 31.5204,
          'driver_longitude': 74.3587,
          'last_heartbeat': now,
        }, 'Truck'),
        isFalse,
      );
      expect(
        GetBrokerCubit.isDriverEligible({
          'availability_status': 'online',
          'vehicle_available': true,
          'status': 'active',
          'vehicle_type': 'Van',
          'driver_latitude': 31.5204,
          'driver_longitude': 74.3587,
          'last_heartbeat': now,
        }, 'Truck'),
        isFalse,
      );
    });

    test('TC-BRK-02: resolves live Broker active orders accurately using onRideDriverCount', () {
      expect(
        GetBrokerCubit.resolveActiveOrdersCount(
          {'accepted_requests': 5, 'completed_requests': 5},
          onRideDriverCount: 2,
        ),
        2,
      );
      expect(
        GetBrokerCubit.resolveActiveOrdersCount(
          {'active_orders_count': 4},
          onRideDriverCount: 1,
        ),
        4,
      );
    });

    test('TC-BRK-03: computes Broker completion, acceptance, and cancellation rates safely', () {
      final valid = BrokerStatsService.computeRates(
        total: 20,
        accepted: 16,
        cancelled: 4,
        completed: 14,
      );
      expect(valid['acceptance_rate'], 80.0);
      expect(valid['cancellation_rate'], 20.0);
      expect(valid['completion_rate'], 87.5);

      final zero = BrokerStatsService.computeRates(
        total: 0,
        accepted: 0,
        cancelled: 0,
        completed: 0,
      );
      expect(zero['acceptance_rate'], 0.0);
      expect(zero['cancellation_rate'], 0.0);
      expect(zero['completion_rate'], 0.0);
    });

    test('TC-BRK-04: normalizes negative distance and handles NaN/missing coordinates cleanly', () {
      expect(DistanceEtaHelper.formatApproximateDistance(-4.2), '~4.2 km away');
      expect(
        DistanceEtaHelper.formatApproximateDistance(double.nan),
        'Distance Unavailable',
      );
      expect(
        DistanceEtaHelper.distanceKm(
          fromLat: null,
          fromLng: 74.3,
          toLat: 31.5,
          toLng: 74.3,
        ),
        isNull,
      );
    });

    test('TC-BRK-05: isolates Broker Dark Theme state from User and Driver theme cubits', () async {
      SharedPreferences.setMockInitialValues({});
      final brokerTheme = BrokerThemeCubit();
      final userTheme = ThemeCubit();
      final driverTheme = DriverThemeCubit();

      await brokerTheme.setDarkMode(true, uid: 'brk_1');
      expect(brokerTheme.state, ThemeMode.dark);
      expect(userTheme.state, ThemeMode.light);
      expect(driverTheme.state, ThemeMode.light);

      await brokerTheme.close();
      await userTheme.close();
      await driverTheme.close();
    });

    test('TC-BRK-06: retries pending order sync cleanly after transient failure without duplicating orders', () async {
      final store = _InMemPendingStore();
      final committed = <String>[];
      final server = <String>{};
      int attempts = 0;
      DateTime now = DateTime(2026, 12, 16, 12);

      final svc = PendingOrderSyncService(
        store: store,
        clock: () => now,
        random: Random(1),
        orderExists: (id) async => server.contains(id),
        commit: (o) async {
          attempts++;
          if (attempts == 1) {
            throw FirebaseException(
              plugin: 'cloud_firestore',
              code: 'resource-exhausted',
              message: 'Quota exceeded.',
            );
          }
          committed.add(o.orderId);
          server.add(o.orderId);
        },
        allocateOrderNo: () async => '777',
        onSynced: (_) async {},
      );
      await svc.setUser('usr_1');

      final op = PendingOrderOperation(
        orderId: 'ord_sync_1',
        userUid: 'usr_1',
        brokerId: 'brk_1',
        data: {'orderId': 'ord_sync_1', 'status': 'pending'},
        createdAt: now,
      );
      await svc.enqueue(op);
      final first = await svc.syncNow(force: true);
      expect(first.synced, 0);
      expect(first.stillPending, 1);

      final second = await svc.syncNow(force: true);
      expect(second.synced, 1);
      expect(committed, ['ord_sync_1']);
      expect(await store.load('usr_1'), isEmpty);
      svc.cancelTimer();
    });
  });
}
