import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:trucklinkai_orignal/Core/Services/brokerStatsService.dart';
import 'package:trucklinkai_orignal/Core/Theme/appTheme.dart';
import 'package:trucklinkai_orignal/Core/Theme/themeCubit.dart';
import 'package:trucklinkai_orignal/Features/User%20Module/Models/savedAddressModel.dart';
import 'package:trucklinkai_orignal/Features/User%20Module/Pages/shipperSupportPage.dart';

void main() {
  group('SavedAddressModel', () {
    test('parses Firestore map and converts to LocationModel preserving full address and coordinates', () {
      final model = SavedAddressModel.fromMap(
        {
          'title': 'Warehouse',
          'address': 'Plot 12, Industrial Estate, Sector I-9',
          'city': 'Islamabad',
          'latitude': 33.6612,
          'longitude': 73.0489,
          'details': 'Gate 3',
          'is_default': true,
        },
        id: 'addr_1',
      );

      expect(model.id, 'addr_1');
      expect(model.title, 'Warehouse');
      expect(model.city, 'Islamabad');
      expect(model.isDefault, isTrue);

      final loc = model.toLocationModel();
      expect(loc.city, 'Islamabad');
      expect(loc.address, 'Plot 12, Industrial Estate, Sector I-9 (Gate 3)');
      expect(loc.latitude, 33.6612);
      expect(loc.longitude, 73.0489);
    });
  });

  group('ThemeCubit & AppTheme', () {
    test('persists dark mode per user across cubit restarts', () async {
      SharedPreferences.setMockInitialValues({});

      final cubit1 = ThemeCubit();
      await cubit1.loadTheme(uid: 'user_abc');
      expect(cubit1.state, ThemeMode.light);

      await cubit1.setDarkMode(true, uid: 'user_abc');
      expect(cubit1.state, ThemeMode.dark);
      await cubit1.close();

      final cubit2 = ThemeCubit();
      await cubit2.loadTheme(uid: 'user_abc');
      expect(cubit2.state, ThemeMode.dark);
      await cubit2.close();
    });

    test('lightTheme and darkTheme have distinct brightness', () {
      expect(AppTheme.lightTheme.brightness, Brightness.light);
      expect(AppTheme.darkTheme.brightness, Brightness.dark);
    });
  });

  group('ShipperSupportPage', () {
    test('uses configured support email and subject', () {
      expect(ShipperSupportPage.supportEmail, 'trucklinkaiproject@gmail.com');
      expect(ShipperSupportPage.supportSubject, 'TruckLink AI – Customer Support');
    });
  });

  group('BrokerStatsService Acceptance Rate Tests 13 & 14', () {
    test('computes 100%, 60%, 70% accurately and never exceeds 100%', () {
      expect(
        BrokerStatsService.computeRates(total: 3, accepted: 3, cancelled: 0, completed: 0)['acceptance_rate'],
        100.0,
      );
      expect(
        BrokerStatsService.computeRates(total: 5, accepted: 3, cancelled: 0, completed: 0)['acceptance_rate'],
        60.0,
      );
      expect(
        BrokerStatsService.computeRates(total: 10, accepted: 7, cancelled: 0, completed: 0)['acceptance_rate'],
        70.0,
      );
      // Guard against corrupted counters where accepted > total or completed > accepted
      final clamped = BrokerStatsService.computeRates(total: 1, accepted: 3, cancelled: 0, completed: 19);
      expect(clamped['acceptance_rate'], lessThanOrEqualTo(100.0));
      expect(clamped['completion_rate'], lessThanOrEqualTo(100.0));
      expect(
        BrokerStatsService.computeRates(total: 0, accepted: 0, cancelled: 0, completed: 0)['acceptance_rate'],
        0.0,
      );
    });
  });
}

