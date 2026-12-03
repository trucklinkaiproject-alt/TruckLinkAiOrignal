import 'package:flutter_test/flutter_test.dart';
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
}

