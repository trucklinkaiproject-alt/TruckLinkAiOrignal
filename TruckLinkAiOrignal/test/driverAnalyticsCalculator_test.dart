import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:trucklinkai_orignal/Features/Driver%20Module/utils/driverAnalyticsCalculator.dart';

void main() {
  Timestamp ts(DateTime d) => Timestamp.fromDate(d);

  test('dedupes mirrored records by order ID and uses driver payout, not customer fare', () {
    final at = DateTime(2026, 12, 10, 14);
    final records = DriverAnalyticsCalculator.mergeOrders(
      receivedOffers: [
        {'id': 'off1', 'order_id': 'A', 'status': 'completed', 'fare': 9000, 'completed_at': ts(at)},
      ],
      assignedOrders: [
        {
          'id': 'A',
          'order_id': 'A',
          'status': 'completed',
          'customer_fare': 20000,
          'brokerOffer': 18000,
          'driver_fare': 9000,
          'completed_at': ts(at),
        },
      ],
    );
    expect(records, hasLength(1));
    expect(records.single.isCompleted, isTrue);
    expect(records.single.payout, 9000);
  });

  test('separates completed rides from other statuses and never invents a payout', () {
    final day = DateTime(2026, 12, 10, 9);
    final records = DriverAnalyticsCalculator.mergeOrders(
      receivedOffers: [
        {'id': 'o1', 'order_id': 'B', 'status': 'in_transit', 'fare': 5000, 'created_at': ts(day)},
        {'id': 'o2', 'order_id': 'D', 'status': 'rejected_by_driver', 'fare': 7000, 'created_at': ts(day)},
        {'id': 'o3', 'order_id': 'E', 'status': 'driver_offer_sent', 'fare': 3000, 'created_at': ts(day)},
      ],
      assignedOrders: [
        {'id': 'C', 'order_id': 'C', 'status': 'delivered', 'customer_fare': 12000, 'completed_at': ts(day)},
      ],
    );
    final a = DriverAnalyticsCalculator.forDate(records, day);

    expect(a.day.rides, 1); // only the delivered order counts as a ride
    expect(a.day.earnings, 0); // its only amount is the customer fare
    expect(a.day.ridesWithoutPayout, 1);
    expect(a.day.averagePayout, isNull);
    expect(a.dayOtherOrders.active, 1);
    expect(a.dayOtherOrders.cancelled, 1);
    expect(a.dayOtherOrders.pending, 1);
  });

  test('selected day and month use local calendar boundaries and follow the selected date', () {
    final records = [
      DriverOrderRecord(orderId: '1', category: DriverOrderCategory.completed, completedAt: DateTime(2026, 12, 10, 0, 0), payout: 1000),
      DriverOrderRecord(orderId: '2', category: DriverOrderCategory.completed, completedAt: DateTime(2026, 12, 9, 23, 59), payout: 2000),
      DriverOrderRecord(orderId: '3', category: DriverOrderCategory.completed, completedAt: DateTime(2026, 11, 30, 23, 59), payout: 4000),
      DriverOrderRecord(orderId: '4', category: DriverOrderCategory.completed, completedAt: DateTime(2026, 11, 30, 8), payout: 6000),
      const DriverOrderRecord(orderId: '5', category: DriverOrderCategory.completed, payout: 8000),
    ];

    final dec10 = DriverAnalyticsCalculator.forDate(records, DateTime(2026, 12, 10, 18));
    expect(dec10.selectedDay, DateTime(2026, 12, 10));
    expect(dec10.day.rides, 1);
    expect(dec10.day.earnings, 1000);
    expect(dec10.month.rides, 2);
    expect(dec10.month.earnings, 3000);
    expect(dec10.month.averagePayout, 1500);
    expect(dec10.monthDaily, hasLength(31));
    expect(dec10.monthDaily[8].earnings, 2000);
    expect(dec10.bestDayOfMonth!.start, DateTime(2026, 12, 9));
    expect(dec10.overall.rides, 5);
    expect(dec10.overall.earnings, 21000);
    expect(dec10.ridesWithoutDate, 1);

    // Moving to a date in the previous month updates day and month figures.
    final nov30 = DriverAnalyticsCalculator.forDate(records, DateTime(2026, 11, 30));
    expect(nov30.day.rides, 2);
    expect(nov30.day.earnings, 10000);
    expect(nov30.month.rides, 2);
    expect(nov30.month.earnings, 10000);
    expect(nov30.monthDaily, hasLength(30));
    expect(nov30.sixMonths.last.start, DateTime(2026, 11, 1));
    expect(nov30.sixMonths.first.start, DateTime(2026, 6, 1));

    final empty = DriverAnalyticsCalculator.forDate(records, DateTime(2026, 12, 5));
    expect(empty.day.rides, 0);
    expect(empty.day.earnings, 0);
    expect(empty.month.rides, 2);
  });
}
