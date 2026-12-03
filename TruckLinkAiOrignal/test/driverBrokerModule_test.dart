import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:trucklinkai_orignal/Core/Theme/orderStatusColors.dart';
import 'package:trucklinkai_orignal/Features/Broker%20Module/Pages/brokerSupportPage.dart';
import 'package:trucklinkai_orignal/Features/Driver%20Module/Pages/driverSupportPage.dart';
import 'package:trucklinkai_orignal/Features/Driver%20Module/Services/driverLocationService.dart';
import 'package:trucklinkai_orignal/Features/Driver%20Module/bloc/driverLocationBloc/driverLocationCubit.dart';
import 'package:trucklinkai_orignal/Features/User%20Module/Pages/shipperSupportPage.dart';

void main() {
  group('Driver 300s GPS Interval & Isolated Cubit', () {
    test('updateInterval and minFirebaseUpdateInterval are both 300 seconds (5 minutes)', () {
      expect(DriverLocationCubit.updateInterval, const Duration(seconds: 300));
      expect(
        DriverLocationService.minFirebaseUpdateInterval,
        const Duration(seconds: 300),
      );
    });

    test('seedFromDriver, duplicate startTracking guard, pauseTracking and stopTracking work without side effects', () async {
      final cubit = DriverLocationCubit();
      addTearDown(() => cubit.close());

      cubit.seedFromDriver(
        uid: 'driver_1',
        brokerId: 'broker_1',
        isOnline: true,
        latitude: 33.6844,
        longitude: 73.0479,
        currentAddress: 'Islamabad, Pakistan',
      );
      expect(cubit.state.latitude, 33.6844);
      expect(cubit.state.longitude, 73.0479);
      expect(cubit.state.currentAddress, 'Islamabad, Pakistan');

      cubit.startTracking(uid: 'driver_1', brokerId: 'broker_1', isOnline: true);
      expect(cubit.state.isTracking, isTrue);
      expect(cubit.state.statusMessage, 'Auto GPS · 5 min');

      // Calling startTracking again with the same uid must be a no-op (duplicate timer guard)
      cubit.startTracking(uid: 'driver_1', brokerId: 'broker_1', isOnline: true);
      expect(cubit.state.isTracking, isTrue);

      cubit.pauseTracking();
      expect(cubit.state.isTracking, isFalse);

      await cubit.stopTracking();
      expect(cubit.state.isTracking, isFalse);
      expect(cubit.state.latitude, isNull);
    });
  });

  group('Driver & Broker Support Configuration', () {
    test('DriverSupportPage uses configured driver support email and subject', () {
      expect(DriverSupportPage.supportEmail, 'kmr.khan4@gmail.com');
      expect(DriverSupportPage.supportSubject, 'TruckLink AI – Driver Support');
    });

    test('BrokerSupportPage reuses ShipperSupportPage email with Broker subject and display name', () {
      expect(BrokerSupportPage.supportEmail, ShipperSupportPage.supportEmail);
      expect(BrokerSupportPage.supportDisplayName, 'TruckLink AI Project');
      expect(BrokerSupportPage.supportSubject, 'TruckLink AI – Broker Support');
    });
  });

  group('OrderStatusColors', () {
    test('maps all required statuses consistently in Light and Dark Mode', () {
      for (final brightness in [Brightness.light, Brightness.dark]) {
        final completed = OrderStatusColors.foreground('Completed', brightness: brightness);
        final delivered = OrderStatusColors.foreground('Delivered', brightness: brightness);
        final pending = OrderStatusColors.foreground('Pending', brightness: brightness);
        final waitingDriver = OrderStatusColors.foreground('Waiting for Driver Acceptance', brightness: brightness);
        final waitingShipper = OrderStatusColors.foreground('Waiting for Shipper Response', brightness: brightness);
        final accepted = OrderStatusColors.foreground('Accepted', brightness: brightness);
        final offerSent = OrderStatusColors.foreground('Offer Sent by Broker', brightness: brightness);
        final inTransit = OrderStatusColors.foreground('In Transit', brightness: brightness);
        final cancelled = OrderStatusColors.foreground('Cancelled', brightness: brightness);
        final rejected = OrderStatusColors.foreground('Rejected', brightness: brightness);

        expect(completed, delivered);
        expect(pending, waitingDriver);
        expect(pending, waitingShipper);
        expect(accepted, offerSent);
        expect(cancelled, rejected);

        // Distinct semantic categories
        expect(completed, isNot(pending));
        expect(completed, isNot(accepted));
        expect(inTransit, isNot(accepted));
        expect(cancelled, isNot(pending));
      }
    });
  });
}

