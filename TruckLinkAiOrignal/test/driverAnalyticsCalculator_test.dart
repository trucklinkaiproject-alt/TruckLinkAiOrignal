import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:trucklinkai_orignal/Features/Driver%20Module/utils/driverAnalyticsCalculator.dart';

void main() {
  final now = DateTime(2026, 12, 10, 15, 30);
  Timestamp ts(DateTime d) => Timestamp.fromDate(d);

  test('dedupes mirrored records by order ID and uses driver payout, not customer fare', () {
    final rides = DriverAnalyticsCalculator.mergeCompletedRides(
      receivedOffers: [
        {'id': 'off1', 'order_id': 'A', 'status': 'completed', 'fare': 9000, 'completed_at': ts(now)},
      ],
      assignedOrders: [
        {
          'id': 'A',
          'order_id': 'A',
          'status': 'completed',
          'customer_fare': 20000,
          'brokerOffer': 18000,
          'driver_fare': 9000,
          'completed_at': ts(now),
        },
      ],
    );
    expect(rides, hasLength(1));
    expect(rides.single.payout, 9000);
  });

  test('ignores non-completed rides and never invents a payout', () {
    final rides = DriverAnalyticsCalculator.mergeCompletedRides(
      receivedOffers: [
        {'id': 'o1', 'order_id': 'B', 'status': 'in_transit', 'fare': 5000},
      ],
      assignedOrders: [
        {'id': 'C', 'order_id': 'C', 'status': 'delivered', 'customer_fare': 12000, 'completed_at': ts(now)},
      ],
    );
    expect(rides.map((r) => r.orderId), ['C']);
    expect(rides.single.payout, isNull);

    final s = DriverAnalyticsCalculator.summarize(rides, now);
    expect(s.overall.rides, 1);
    expect(s.overall.earnings, 0);
    expect(s.overall.ridesWithoutPayout, 1);
    expect(s.averagePayout, isNull);
  });

  test('uses local day and month boundaries', () {
    final rides = [
      DriverCompletedRide(orderId: '1', completedAt: DateTime(2026, 12, 10, 0, 0), payout: 1000),
      DriverCompletedRide(orderId: '2', completedAt: DateTime(2026, 12, 9, 23, 59), payout: 2000),
      DriverCompletedRide(orderId: '3', completedAt: DateTime(2026, 11, 30, 23, 59), payout: 4000),
      const DriverCompletedRide(orderId: '4', payout: 8000),
    ];
    final s = DriverAnalyticsCalculator.summarize(rides, now);

    expect(s.today.rides, 1);
    expect(s.today.earnings, 1000);
    expect(s.month.rides, 2);
    expect(s.month.earnings, 3000);
    expect(s.overall.rides, 4);
    expect(s.overall.earnings, 15000);
    expect(s.ridesWithoutDate, 1);
    expect(s.last7Days, hasLength(7));
    expect(s.last7Days.last.day, DateTime(2026, 12, 10));
    expect(s.last7Days.last.earnings, 1000);
    expect(s.last7Days[5].earnings, 2000);
  });
}
