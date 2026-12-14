import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:trucklinkai_orignal/Features/Driver%20Module/Pages/transporterHomePage.dart';

void main() {
  Future<void> pumpSection(
    WidgetTester tester, {
    required double viewportWidth,
    required String driverId,
    required String gpsLocation,
    double textScale = 1.0,
  }) async {
    await tester.binding.setSurfaceSize(Size(viewportWidth, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    // Mirror outer page padding (~16 each side) + profile card padding (18 each side)
    await tester.pumpWidget(
      MaterialApp(
        home: MediaQuery(
          data: MediaQueryData(
            size: Size(viewportWidth, 800),
            textScaler: TextScaler.linear(textScale),
          ),
          child: Scaffold(
            body: SingleChildScrollView(
              padding: const EdgeInsets.all(16),
              child: Container(
                width: double.infinity,
                padding: const EdgeInsets.all(18),
                child: DriverIdentityLocationSection(
                  driverId: driverId,
                  gpsLocation: gpsLocation,
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  group('DriverIdentityLocationSection responsive layout tests', () {
    const shortId = 'DRV-101';
    const veryLongId = 'X9kLmNpQrStUvWxYz1234567890AbCdEfGhIjKl';
    const stdGps = '33.6844, 73.0479';
    const longGps = '-122.4194, 37.7749 (Precision)';

    testWidgets('short Driver ID and standard GPS stay aligned side-by-side without overflow on 360px phone', (
      tester,
    ) async {
      await pumpSection(
        tester,
        viewportWidth: 360,
        driverId: shortId,
        gpsLocation: stdGps,
      );

      expect(tester.takeException(), isNull);
      expect(find.text(shortId), findsOneWidget);
      expect(find.text(stdGps), findsOneWidget);

      final idRect = tester.getRect(find.text(shortId));
      final gpsRect = tester.getRect(find.text(stdGps));
      expect(idRect.right + 16 <= gpsRect.left + 0.1, isTrue);
    });

    testWidgets('very long Driver ID wraps completely without ellipsis or overlapping GPS on 360px & 412px phones', (
      tester,
    ) async {
      for (final width in [360.0, 412.0]) {
        await pumpSection(
          tester,
          viewportWidth: width,
          driverId: veryLongId,
          gpsLocation: stdGps,
        );

        expect(tester.takeException(), isNull);
        final idTextWidget = tester.widget<Text>(find.text(veryLongId));
        expect(idTextWidget.softWrap, isTrue);
        expect(idTextWidget.overflow, isNull);
        expect(idTextWidget.maxLines, isNull);

        // Long unbroken ID must wrap onto more than one line inside allocated column
        final idRect = tester.getRect(find.text(veryLongId));
        expect(idRect.height > 20.0, isTrue);

        // Columns must have >= 16px separation and zero horizontal overlap
        final columns = find.byType(DriverDetailItem);
        expect(columns, findsNWidgets(2));
        final idColRect = tester.getRect(columns.at(0));
        final gpsColRect = tester.getRect(columns.at(1));
        expect(idColRect.right + 16 <= gpsColRect.left + 0.1, isTrue);
      }
    });

    testWidgets('long GPS coordinates wrap cleanly without overlapping Driver ID', (
      tester,
    ) async {
      await pumpSection(
        tester,
        viewportWidth: 360,
        driverId: veryLongId,
        gpsLocation: longGps,
      );

      expect(tester.takeException(), isNull);
      final gpsWidget = tester.widget<Text>(find.text(longGps));
      expect(gpsWidget.softWrap, isTrue);
      expect(gpsWidget.overflow, isNull);

      final columns = find.byType(DriverDetailItem);
      final idColRect = tester.getRect(columns.at(0));
      final gpsColRect = tester.getRect(columns.at(1));
      expect(idColRect.right + 16 <= gpsColRect.left + 0.1, isTrue);
    });

    testWidgets('stacks Driver ID and GPS Location vertically on very narrow 320px screen or large text scale', (
      tester,
    ) async {
      await pumpSection(
        tester,
        viewportWidth: 320,
        driverId: veryLongId,
        gpsLocation: longGps,
      );

      expect(tester.takeException(), isNull);
      final columns = find.byType(DriverDetailItem);
      final idColRect = tester.getRect(columns.at(0));
      final gpsColRect = tester.getRect(columns.at(1));
      expect(gpsColRect.top >= idColRect.bottom + 9.0, isTrue);

      // Standard phone with 1.35x accessibility text scale should also stack cleanly
      await pumpSection(
        tester,
        viewportWidth: 360,
        driverId: veryLongId,
        gpsLocation: stdGps,
        textScale: 1.35,
      );

      expect(tester.takeException(), isNull);
      final columnsScaled = find.byType(DriverDetailItem);
      final idScaledRect = tester.getRect(columnsScaled.at(0));
      final gpsScaledRect = tester.getRect(columnsScaled.at(1));
      expect(gpsScaledRect.top >= idScaledRect.bottom + 9.0, isTrue);
    });

    testWidgets('stays side-by-side and aligned cleanly on tablet (768px) and desktop/web (1200px)', (
      tester,
    ) async {
      for (final width in [768.0, 1200.0]) {
        await pumpSection(
          tester,
          viewportWidth: width,
          driverId: veryLongId,
          gpsLocation: stdGps,
        );

        expect(tester.takeException(), isNull);
        final columns = find.byType(DriverDetailItem);
        final idColRect = tester.getRect(columns.at(0));
        final gpsColRect = tester.getRect(columns.at(1));
        expect(idColRect.right + 16 <= gpsColRect.left + 0.1, isTrue);
        expect((idColRect.top - gpsColRect.top).abs() < 1.0, isTrue);
      }
    });
  });
}
