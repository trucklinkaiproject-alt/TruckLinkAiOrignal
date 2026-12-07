import 'package:flutter_test/flutter_test.dart';
import 'package:trucklinkai_orignal/Features/User%20Module/Models/locationModel.dart';
import 'package:trucklinkai_orignal/Features/User%20Module/Pages/createorderpage.dart';
import 'package:trucklinkai_orignal/Features/User%20Module/bloc/getBrokerBloc/getBrokerCubit.dart';

void main() {
  group('GetBrokerCubit.matchesVehicleType', () {
    test('matches exact strings identically', () {
      expect(GetBrokerCubit.matchesVehicleType('Trailer', 'Trailer'), isTrue);
      expect(GetBrokerCubit.matchesVehicleType('Truck', 'Truck'), isTrue);
      expect(GetBrokerCubit.matchesVehicleType('Container', 'Container'), isTrue);
      expect(GetBrokerCubit.matchesVehicleType('Shahzore', 'Shahzore'), isTrue);
    });

    test('matches case-insensitively with varying spaces and hyphens', () {
      expect(GetBrokerCubit.matchesVehicleType('trailer', 'Trailer'), isTrue);
      expect(GetBrokerCubit.matchesVehicleType('PICKUP TRUCK', 'PickUp Truck'), isTrue);
      expect(GetBrokerCubit.matchesVehicleType('pickup-truck', 'PickUp Truck'), isTrue);
      expect(GetBrokerCubit.matchesVehicleType('loader_rickshaw', 'Loader Rickshaw'), isTrue);
    });

    test('matches compound vehicle types like Trailer Truck to Trailer', () {
      expect(GetBrokerCubit.matchesVehicleType('Trailer Truck', 'Trailer'), isTrue);
      expect(GetBrokerCubit.matchesVehicleType('Container Truck', 'Container'), isTrue);
    });

    test('rejects mismatched vehicle types', () {
      expect(GetBrokerCubit.matchesVehicleType('Truck', 'Trailer'), isFalse);
      expect(GetBrokerCubit.matchesVehicleType('Loader Rickshaw', 'Shahzore'), isFalse);
      expect(GetBrokerCubit.matchesVehicleType('Van', 'Container'), isFalse);
    });

    test('handles null, empty, or whitespace safely without throwing', () {
      expect(GetBrokerCubit.matchesVehicleType(null, 'Trailer'), isFalse);
      expect(GetBrokerCubit.matchesVehicleType('', 'Trailer'), isFalse);
      expect(GetBrokerCubit.matchesVehicleType('   ', 'Trailer'), isFalse);
    });
  });

  group('GetBrokerCubit eligibility rules (Module 5 & Test 10)', () {
    test('isBrokerOnline rejects blocked, suspended, and offline brokers', () {
      expect(
        GetBrokerCubit.isBrokerOnline({'status': 'online', 'availability_status': 'online'}),
        isTrue,
      );
      expect(
        GetBrokerCubit.isBrokerOnline({'status': 'blocked', 'availability_status': 'online'}),
        isFalse,
      );
      expect(
        GetBrokerCubit.isBrokerOnline({'status': 'active', 'availability_status': 'offline'}),
        isFalse,
      );
      expect(
        GetBrokerCubit.isBrokerOnline({'status': 'active', 'is_online': false}),
        isFalse,
      );
    });

    test('isDriverEligible excludes offline, on_ride, blocked, or wrong vehicle drivers', () {
      expect(
        GetBrokerCubit.isDriverEligible({
          'status': 'active',
          'availability_status': 'online',
          'vehicle_available': true,
          'vehicle_type': 'Truck',
        }, 'Truck'),
        isTrue,
      );
      expect(
        GetBrokerCubit.isDriverEligible({
          'status': 'active',
          'availability_status': 'offline',
          'vehicle_available': false,
          'vehicle_type': 'Truck',
        }, 'Truck'),
        isFalse,
      );
      expect(
        GetBrokerCubit.isDriverEligible({
          'status': 'active',
          'availability_status': 'on_ride',
          'vehicle_type': 'Truck',
        }, 'Truck'),
        isFalse,
      );
      expect(
        GetBrokerCubit.isDriverEligible({
          'status': 'blocked',
          'availability_status': 'online',
          'vehicle_available': true,
          'vehicle_type': 'Truck',
        }, 'Truck'),
        isFalse,
      );
      expect(
        GetBrokerCubit.isDriverEligible({
          'status': 'active',
          'availability_status': 'online',
          'vehicle_available': true,
          'vehicle_type': 'Van',
        }, 'Truck'),
        isFalse,
      );
    });

    test('isDriverStrictlyOnlineAndLocated separates online+fresh GPS from offline/stale/no-GPS drivers', () {
      final freshTime = DateTime.now().subtract(const Duration(seconds: 20));
      final staleTime = DateTime.now().subtract(const Duration(minutes: 5));

      expect(
        GetBrokerCubit.isDriverStrictlyOnlineAndLocated({
          'status': 'active',
          'availability_status': 'online',
          'vehicle_available': true,
          'vehicle_type': 'Truck',
          'driver_latitude': 33.6844,
          'driver_longitude': 73.0479,
          'last_seen': freshTime,
        }, 'Truck'),
        isTrue,
      );

      // Missing GPS -> not strictly online/located
      expect(
        GetBrokerCubit.isDriverStrictlyOnlineAndLocated({
          'status': 'active',
          'availability_status': 'online',
          'vehicle_available': true,
          'vehicle_type': 'Truck',
          'last_seen': freshTime,
        }, 'Truck'),
        isFalse,
      );

      // Stale last_seen -> not strictly online/located
      expect(
        GetBrokerCubit.isDriverStrictlyOnlineAndLocated({
          'status': 'active',
          'availability_status': 'online',
          'vehicle_available': true,
          'vehicle_type': 'Truck',
          'driver_latitude': 33.6844,
          'driver_longitude': 73.0479,
          'last_seen': staleTime,
        }, 'Truck'),
        isFalse,
      );

      // manual_offline -> excluded from online, still vehicle-matched for offline section
      final offlineDriver = {
        'status': 'active',
        'availability_status': 'offline',
        'manual_offline': true,
        'vehicle_type': 'Truck',
        'driver_latitude': 33.6844,
        'driver_longitude': 73.0479,
        'last_seen': freshTime,
      };
      expect(GetBrokerCubit.isDriverVehicleMatch(offlineDriver, 'Truck'), isTrue);
      expect(GetBrokerCubit.isDriverStrictlyOnlineAndLocated(offlineDriver, 'Truck'), isFalse);
    });
  });

  group('CreateOrderPage.areLocationModelsIdentical', () {
    test('detects identical coordinates or normalized address+city', () {
      final locA = LocationModel(
        address: 'F-8 Markaz, Islamabad',
        city: 'Islamabad',
        latitude: 33.7104,
        longitude: 73.0419,
      );
      final locASameCoords = LocationModel(
        address: 'Different label nearby',
        city: 'Islamabad',
        latitude: 33.7105,
        longitude: 73.0420,
      );
      final locASameAddress = LocationModel(
        address: 'f-8 markaz, islamabad ',
        city: 'ISLAMABAD',
        latitude: 33.9000,
        longitude: 73.5000,
      );
      final locB = LocationModel(
        address: 'Saddar, Rawalpindi',
        city: 'Rawalpindi',
        latitude: 33.5973,
        longitude: 73.0537,
      );

      expect(CreateOrderPage.areLocationModelsIdentical(locA, locASameCoords), isTrue);
      expect(CreateOrderPage.areLocationModelsIdentical(locA, locASameAddress), isTrue);
      expect(CreateOrderPage.areLocationModelsIdentical(locA, locB), isFalse);
      expect(CreateOrderPage.areLocationModelsIdentical(locA, null), isFalse);
    });
  });
}
