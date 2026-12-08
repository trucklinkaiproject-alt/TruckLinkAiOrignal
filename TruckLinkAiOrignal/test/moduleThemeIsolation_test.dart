import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:trucklinkai_orignal/Core/Theme/brokerThemeCubit.dart';
import 'package:trucklinkai_orignal/Core/Theme/driverThemeCubit.dart';
import 'package:trucklinkai_orignal/Core/Theme/themeCubit.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Module-wise Theme Isolation & Independent Persistence', () {
    test('toggling one module theme never affects the other two modules', () async {
      SharedPreferences.setMockInitialValues({});

      final userTheme = ThemeCubit();
      final brokerTheme = BrokerThemeCubit();
      final driverTheme = DriverThemeCubit();

      expect(userTheme.state, ThemeMode.light);
      expect(brokerTheme.state, ThemeMode.light);
      expect(driverTheme.state, ThemeMode.light);

      // Driver enables Dark Mode -> User & Broker stay Light
      await driverTheme.setDarkMode(true, uid: 'driver_1');
      expect(driverTheme.state, ThemeMode.dark);
      expect(userTheme.state, ThemeMode.light);
      expect(brokerTheme.state, ThemeMode.light);

      // Broker enables Dark Mode -> User stays Light
      await brokerTheme.setDarkMode(true, uid: 'broker_1');
      expect(brokerTheme.state, ThemeMode.dark);
      expect(userTheme.state, ThemeMode.light);

      // Driver switches back to Light -> Broker stays Dark
      await driverTheme.setDarkMode(false, uid: 'driver_1');
      expect(driverTheme.state, ThemeMode.light);
      expect(brokerTheme.state, ThemeMode.dark);

      await userTheme.close();
      await brokerTheme.close();
      await driverTheme.close();
    });

    test('independent persistence restores Driver Dark / Broker Light / User Dark', () async {
      SharedPreferences.setMockInitialValues({});

      final user1 = ThemeCubit();
      final broker1 = BrokerThemeCubit();
      final driver1 = DriverThemeCubit();

      await driver1.setDarkMode(true, uid: 'd1');
      await broker1.setDarkMode(false, uid: 'b1');
      await user1.setDarkMode(true, uid: 'u1');

      await user1.close();
      await broker1.close();
      await driver1.close();

      // Simulate fresh app restart with new cubit instances
      final user2 = ThemeCubit();
      final broker2 = BrokerThemeCubit();
      final driver2 = DriverThemeCubit();

      await driver2.loadTheme(uid: 'd1');
      await broker2.loadTheme(uid: 'b1');
      await user2.loadTheme(uid: 'u1');

      expect(driver2.state, ThemeMode.dark);
      expect(broker2.state, ThemeMode.light);
      expect(user2.state, ThemeMode.dark);

      await user2.close();
      await broker2.close();
      await driver2.close();
    });
  });
}
