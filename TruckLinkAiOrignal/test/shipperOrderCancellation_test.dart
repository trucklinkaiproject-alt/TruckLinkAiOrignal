import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:trucklinkai_orignal/Features/Broker%20Module/Pages/brokerOrderPage.dart';
import 'package:trucklinkai_orignal/Features/User%20Module/Services/shipperOrderCancellationService.dart';

void main() {
  const uid = 'shipper_1';
  ShipperCancelEligibility check(Map<String, dynamic> order) =>
      ShipperOrderCancellationService.evaluate({'userUid': uid, ...order}, uid: uid);

  group('Shipper cancellation eligibility (before driver assignment only)', () {
    test('allowed at every stage before a driver is assigned', () {
      expect(check({'status': 'pending'}), ShipperCancelEligibility.allowed);
      expect(check({'status': 'fare_offered', 'brokerOffer': 10000}), ShipperCancelEligibility.allowed);
      expect(check({'status': 'accepted', 'shipper_decision': 'accepted', 'customer_fare': 10000}),
          ShipperCancelEligibility.allowed);
      // Driver rejected the offer: assignment cleared, awaiting a new driver.
      expect(check({'status': 'accepted', 'assigned_driver_id': null, 'driver_rejected': true}),
          ShipperCancelEligibility.allowed);
    });

    test('blocked once a driver is assigned, whatever the status label says', () {
      expect(check({'status': 'accepted', 'assigned_driver_id': 'drv_9'}), ShipperCancelEligibility.driverAssigned);
      expect(check({'status': 'driver_offer_sent', 'assigned_driver_id': 'drv_9'}),
          ShipperCancelEligibility.driverAssigned);
      expect(check({'status': 'accepted_by_driver', 'assigned_driver_id': 'drv_9'}),
          ShipperCancelEligibility.driverAssigned);
      expect(check({'status': 'in_transit'}), ShipperCancelEligibility.driverAssigned);
    });

    test('blocked for completed, cancelled, rejected and other users', () {
      expect(check({'status': 'completed'}), ShipperCancelEligibility.completed);
      expect(check({'status': 'cancelled'}), ShipperCancelEligibility.alreadyCancelled);
      expect(check({'status': 'rejected'}), ShipperCancelEligibility.rejected);
      expect(
        ShipperOrderCancellationService.evaluate({'userUid': 'someone_else', 'status': 'pending'}, uid: uid),
        ShipperCancelEligibility.notOwner,
      );
    });

    test('blocked message matches the required wording', () {
      expect(
        ShipperOrderCancellationService.messageFor(ShipperCancelEligibility.driverAssigned),
        "You can't cancel this request because the driver has already been assigned and is on the way.",
      );
    });
  });

  group('Broker credit reversal amount', () {
    test('reverses exactly the customer fare credited after acceptance', () {
      expect(
        ShipperOrderCancellationService.creditedAmount(
            {'shipper_decision': 'accepted', 'customer_fare': 10000, 'brokerOffer': 12000}),
        10000,
      );
    });

    test('no reversal when nothing was credited', () {
      expect(ShipperOrderCancellationService.creditedAmount({'status': 'pending'}), isNull);
      expect(ShipperOrderCancellationService.creditedAmount({'status': 'fare_offered', 'brokerOffer': 9000}), isNull);
      expect(ShipperOrderCancellationService.creditedAmount({'shipper_decision': 'accepted'}), isNull);
    });
  });

  testWidgets('Broker order card labels shipper cancellations', (tester) async {
    await tester.pumpWidget(const MaterialApp(
      home: Scaffold(
        body: Column(children: [
          OrderCard(order: {
            'orderNo': '1001',
            'pickupCity': 'Lahore',
            'dropCity': 'Karachi',
            'status': 'cancelled',
            'cancelled_by': 'shipper',
          }),
          OrderCard(order: {
            'orderNo': '1002',
            'pickupCity': 'Lahore',
            'dropCity': 'Multan',
            'status': 'cancelled',
          }),
        ]),
      ),
    ));
    expect(find.text('Cancelled by Shipper'), findsOneWidget);
    expect(find.text('cancelled'), findsOneWidget);
  });
}
