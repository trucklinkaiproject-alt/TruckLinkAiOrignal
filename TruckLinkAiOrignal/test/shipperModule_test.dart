import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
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
}

