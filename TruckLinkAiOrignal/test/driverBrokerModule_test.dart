import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:trucklinkai_orignal/Core/Theme/appTheme.dart';
import 'package:trucklinkai_orignal/Core/Theme/driverThemeCubit.dart';
import 'package:trucklinkai_orignal/Core/Theme/orderStatusColors.dart';
import 'package:trucklinkai_orignal/Core/Theme/themeCubit.dart';
import 'package:trucklinkai_orignal/Core/Widgets/appSkeleton.dart';
import 'package:trucklinkai_orignal/Features/User%20Module/Widgets/ordercontainer.dart';
import 'package:trucklinkai_orignal/Features/Broker%20Module/Pages/brokerSupportPage.dart';
import 'package:trucklinkai_orignal/Features/Driver%20Module/Pages/driverSupportPage.dart';
import 'package:trucklinkai_orignal/Features/Driver%20Module/Services/driverLocationService.dart';
import 'package:trucklinkai_orignal/Features/Driver%20Module/bloc/driverLocationBloc/driverLocationCubit.dart';
import 'package:trucklinkai_orignal/Features/User%20Module/Pages/shipperSupportPage.dart';

void main() {
  group('Driver 5s GPS Interval & Isolated Cubit', () {
    test('updateInterval and minFirebaseUpdateInterval are both 5 seconds', () {
      expect(DriverLocationCubit.updateInterval, const Duration(seconds: 5));
      expect(
        DriverLocationService.minFirebaseUpdateInterval,
        const Duration(seconds: 5),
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
      expect(cubit.state.statusMessage, 'Auto GPS · 5s');

      // Calling startTracking again with the same uid must be a no-op (duplicate timer guard)
      cubit.startTracking(uid: 'driver_1', brokerId: 'broker_1', isOnline: true);
      expect(cubit.state.isTracking, isTrue);

      cubit.pauseTracking();
      expect(cubit.state.isTracking, isFalse);

      await cubit.stopTracking();
      expect(cubit.state.isTracking, isFalse);
      expect(cubit.state.latitude, isNull);
    });

    test('DriverThemeCubit isolates Driver theme from global ThemeCubit', () async {
      SharedPreferences.setMockInitialValues({});
      final globalCubit = ThemeCubit();
      final driverCubit = DriverThemeCubit();
      addTearDown(() async {
        await globalCubit.close();
        await driverCubit.close();
      });

      await globalCubit.loadTheme(uid: 'shipper_1');
      await driverCubit.loadTheme(uid: 'driver_1');
      expect(globalCubit.state, ThemeMode.light);
      expect(driverCubit.state, ThemeMode.light);

      await driverCubit.setDarkMode(true, uid: 'driver_1');
      expect(driverCubit.state, ThemeMode.dark);
      expect(globalCubit.state, ThemeMode.light); // Unchanged for other roles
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

  group('AppSkeleton & OrderContainer', () {
    testWidgets('OrderListSkeleton and OrderDetailSkeleton render in Light and Dark themes', (tester) async {
      for (final theme in [AppTheme.lightTheme, AppTheme.darkTheme]) {
        await tester.pumpWidget(
          MaterialApp(
            theme: theme,
            home: const Scaffold(
              body: SingleChildScrollView(
                child: Column(
                  children: [
                    OrderListSkeleton(count: 2),
                    EntityListSkeleton(count: 2),
                    NotificationListSkeleton(count: 2),
                  ],
                ),
              ),
            ),
          ),
        );
        await tester.pump(const Duration(milliseconds: 200));
        expect(find.byType(OrderCardSkeleton), findsNWidgets(2));
        expect(find.byType(EntityCardSkeleton), findsNWidgets(2));
      }
    });

    testWidgets('OrderDetailSkeleton renders cleanly in Dark Mode', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.darkTheme,
          home: const Scaffold(body: OrderDetailSkeleton()),
        ),
      );
      await tester.pump(const Duration(milliseconds: 200));
      expect(find.byType(ShimmerBox), findsWidgets);
    });

    testWidgets('OrderContainer uses rounded Material/InkWell and renders order info', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          home: Scaffold(
            body: OrderContainer(
              onTap: () {},
              orderNumber: '84',
              pickupLocation: 'Abbottabad',
              dropLocation: 'Islamabad',
              date: '07 Dec 2026',
              status: 'Pending',
            ),
          ),
        ),
      );
      expect(find.text('Order #84'), findsOneWidget);
      expect(find.text('Pending'), findsOneWidget);
      final inkWell = tester.widget<InkWell>(find.byType(InkWell));
      expect(inkWell.borderRadius, BorderRadius.circular(14));
    });
  });
}

