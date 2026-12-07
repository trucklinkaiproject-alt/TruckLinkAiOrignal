import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:trucklinkai_orignal/Core/Services/reverseGeocodingService.dart';
import 'package:trucklinkai_orignal/Features/User%20Module/Models/locationModel.dart';
import 'package:trucklinkai_orignal/Features/User%20Module/Pages/createorderpage.dart';
import 'package:trucklinkai_orignal/Features/User%20Module/Pages/mapscreenpage.dart';

void main() {
  group('ReverseGeocodingService validators', () {
    test('areValidCoordinates validates bounds and rejects 0,0 or non-finite values', () {
      expect(ReverseGeocodingService.areValidCoordinates(33.6844, 73.0479), isTrue);
      expect(ReverseGeocodingService.areValidCoordinates(0.0, 0.0), isFalse);
      expect(ReverseGeocodingService.areValidCoordinates(95.0, 73.0), isFalse);
      expect(ReverseGeocodingService.areValidCoordinates(33.6, 185.0), isFalse);
      expect(ReverseGeocodingService.areValidCoordinates(double.nan, 73.0), isFalse);
      expect(ReverseGeocodingService.areValidCoordinates(null, 73.0), isFalse);
    });

    test('isValidReadableAddress rejects coordinate strings and placeholders', () {
      expect(ReverseGeocodingService.isValidReadableAddress(null), isFalse);
      expect(ReverseGeocodingService.isValidReadableAddress(''), isFalse);
      expect(ReverseGeocodingService.isValidReadableAddress('Selected Location'), isFalse);
      expect(ReverseGeocodingService.isValidReadableAddress('Custom Map Location'), isFalse);
      expect(ReverseGeocodingService.isValidReadableAddress('Lat: 33.68440, Lng: 73.04790'), isFalse);
      expect(ReverseGeocodingService.isValidReadableAddress('33.68440, 73.04790'), isFalse);
      expect(
        ReverseGeocodingService.isValidReadableAddress(
          'Jinnah Avenue, Blue Area, Islamabad, Pakistan',
        ),
        isTrue,
      );
    });
  });

  group('CreateOrderPage.validateShipmentLocations', () {
    test('blocks submission when coordinates or readable addresses are missing or identical', () {
      expect(
        CreateOrderPage.validateShipmentLocations(
          pickupCity: 'Islamabad',
          pickupAddress: 'Lat: 33.68440, Lng: 73.04790',
          pickupLat: 33.6844,
          pickupLng: 73.0479,
          dropCity: 'Lahore',
          dropAddress: 'Mall Road, Lahore, Pakistan',
          dropLat: 31.5497,
          dropLng: 74.3436,
        ),
        isNotNull,
      );

      expect(
        CreateOrderPage.validateShipmentLocations(
          pickupCity: 'Islamabad',
          pickupAddress: 'F-8 Markaz, Islamabad, Pakistan',
          pickupLat: 0.0,
          pickupLng: 0.0,
          dropCity: 'Lahore',
          dropAddress: 'Mall Road, Lahore, Pakistan',
          dropLat: 31.5497,
          dropLng: 74.3436,
        ),
        isNotNull,
      );

      expect(
        CreateOrderPage.validateShipmentLocations(
          pickupCity: 'Islamabad',
          pickupAddress: 'F-8 Markaz, Islamabad, Pakistan',
          pickupLat: 33.7104,
          pickupLng: 73.0419,
          dropCity: 'Islamabad',
          dropAddress: 'F-8 Markaz, Islamabad, Pakistan',
          dropLat: 33.7104,
          dropLng: 73.0419,
        ),
        contains('cannot be the same'),
      );

      expect(
        CreateOrderPage.validateShipmentLocations(
          pickupCity: 'Islamabad',
          pickupAddress: 'F-8 Markaz, Islamabad, Pakistan',
          pickupLat: 33.7104,
          pickupLng: 73.0419,
          dropCity: 'Lahore',
          dropAddress: 'Mall Road, Lahore, Pakistan',
          dropLat: 31.5497,
          dropLng: 74.3436,
        ),
        isNull,
      );
    });
  });

  group('MapPickerScreen reverse geocoding flow', () {
    testWidgets('disables Confirm during loading and enables after valid address resolves', (tester) async {
      final completer = Completer<ReverseGeocodeResult>();
      LocationModel? poppedResult;

      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: ElevatedButton(
                onPressed: () async {
                  poppedResult = await Navigator.push<LocationModel>(
                    context,
                    MaterialPageRoute(
                      builder: (_) => MapPickerScreen(
                        initialLocation: const LatLng(33.7104, 73.0419),
                        reverseGeocodeOverride: (_, _) => completer.future,
                      ),
                    ),
                  );
                },
                child: const Text('Open Map'),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Open Map'));
      await tester.pump();
      await tester.pump();

      expect(find.text('Finding location address...'), findsOneWidget);
      final confirmDisabled = tester.widget<ElevatedButton>(
        find.widgetWithText(ElevatedButton, 'Resolving Address...'),
      );
      expect(confirmDisabled.onPressed, isNull);

      completer.complete(
        const ReverseGeocodeResult(
          city: 'Islamabad',
          address: 'F-8 Markaz, Islamabad, Pakistan',
          displayName: 'F-8 Markaz, Islamabad, Pakistan',
          title: 'F-8 Markaz',
          subtitle: 'F-8 Markaz, Islamabad, Pakistan',
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('F-8 Markaz'), findsOneWidget);
      expect(find.text('F-8 Markaz, Islamabad, Pakistan'), findsOneWidget);

      final confirmEnabled = tester.widget<ElevatedButton>(
        find.widgetWithText(ElevatedButton, 'Confirm Location'),
      );
      expect(confirmEnabled.onPressed, isNotNull);

      await tester.tap(find.widgetWithText(ElevatedButton, 'Confirm Location'));
      await tester.pumpAndSettle();

      expect(poppedResult, isNotNull);
      expect(poppedResult!.latitude, 33.7104);
      expect(poppedResult!.longitude, 73.0419);
      expect(poppedResult!.address, 'F-8 Markaz, Islamabad, Pakistan');
      expect(poppedResult!.city, 'Islamabad');
    });

    testWidgets('keeps Confirm disabled on failure and resolves cleanly on Retry', (tester) async {
      int attempts = 0;

      await tester.pumpWidget(
        MaterialApp(
          home: MapPickerScreen(
            initialLocation: const LatLng(31.5497, 74.3436),
            reverseGeocodeOverride: (_, _) async {
              attempts++;
              if (attempts == 1) {
                return const ReverseGeocodeResult(
                  city: '',
                  address: '',
                  displayName: '',
                  title: '',
                  subtitle: '',
                  isFallback: true,
                  notice: 'Unable to identify this location. Please select another location or try again.',
                );
              }
              return const ReverseGeocodeResult(
                city: 'Lahore',
                address: 'Mall Road, Lahore, Pakistan',
                displayName: 'Mall Road, Lahore, Pakistan',
                title: 'Mall Road',
                subtitle: 'Mall Road, Lahore, Pakistan',
              );
            },
          ),
        ),
      );

      await tester.pumpAndSettle();

      expect(find.text('Address unavailable'), findsOneWidget);
      expect(find.text('Retry'), findsOneWidget);
      final confirmDisabled = tester.widget<ElevatedButton>(
        find.widgetWithText(ElevatedButton, 'Confirm Location'),
      );
      expect(confirmDisabled.onPressed, isNull);

      await tester.tap(find.text('Retry'));
      await tester.pumpAndSettle();

      expect(find.text('Mall Road'), findsOneWidget);
      expect(find.text('Mall Road, Lahore, Pakistan'), findsOneWidget);
      final confirmEnabled = tester.widget<ElevatedButton>(
        find.widgetWithText(ElevatedButton, 'Confirm Location'),
      );
      expect(confirmEnabled.onPressed, isNotNull);
    });

    testWidgets('ignores earlier slow reverse-geocode response after rapid map tap', (tester) async {
      final firstCompleter = Completer<ReverseGeocodeResult>();
      final secondCompleter = Completer<ReverseGeocodeResult>();
      int callCount = 0;

      await tester.pumpWidget(
        MaterialApp(
          home: MapPickerScreen(
            initialLocation: const LatLng(33.7104, 73.0419),
            reverseGeocodeOverride: (lat, lng) {
              callCount++;
              if (callCount == 1) return firstCompleter.future;
              return secondCompleter.future;
            },
          ),
        ),
      );

      await tester.pump();

      // Tap map at a new point while the first lookup is still in flight
      await tester.tapAt(const Offset(200, 200));
      await tester.pump(const Duration(milliseconds: 400));

      // Complete the second (latest) request first
      secondCompleter.complete(
        const ReverseGeocodeResult(
          city: 'Rawalpindi',
          address: 'Saddar, Rawalpindi, Pakistan',
          displayName: 'Saddar, Rawalpindi, Pakistan',
          title: 'Saddar',
          subtitle: 'Saddar, Rawalpindi, Pakistan',
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Saddar'), findsOneWidget);
      expect(find.text('Saddar, Rawalpindi, Pakistan'), findsOneWidget);

      // Now complete the stale first request — must NOT overwrite Saddar
      firstCompleter.complete(
        const ReverseGeocodeResult(
          city: 'Islamabad',
          address: 'Stale Address, Islamabad, Pakistan',
          displayName: 'Stale Address, Islamabad, Pakistan',
          title: 'Stale Address',
          subtitle: 'Stale Address, Islamabad, Pakistan',
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Saddar'), findsOneWidget);
      expect(find.text('Stale Address'), findsNothing);
    });
  });
}
