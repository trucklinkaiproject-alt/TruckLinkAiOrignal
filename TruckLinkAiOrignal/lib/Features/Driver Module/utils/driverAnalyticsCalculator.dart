import 'package:cloud_firestore/cloud_firestore.dart';

/// One completed ride, de-duplicated across the driver's mirrored records.
class DriverCompletedRide {
  final String orderId;
  final DateTime? completedAt;

  /// Driver payout set by the broker at assignment (`driver_fare` /
  /// `assigned_fare`, or `fare` on the driver's own offer). Never the
  /// customer fare or the broker quote. Null when no payout was recorded.
  final double? payout;
  final int? durationSeconds;

  const DriverCompletedRide({
    required this.orderId,
    this.completedAt,
    this.payout,
    this.durationSeconds,
  });
}

class DriverPeriodStats {
  final int rides;
  final double earnings;

  /// Completed rides in this period that have no recorded driver payout.
  final int ridesWithoutPayout;

  const DriverPeriodStats({
    this.rides = 0,
    this.earnings = 0,
    this.ridesWithoutPayout = 0,
  });
}

class DriverDailyPoint {
  final DateTime day;
  final int rides;
  final double earnings;
  const DriverDailyPoint(this.day, this.rides, this.earnings);
}

class DriverAnalyticsSummary {
  final DriverPeriodStats today;
  final DriverPeriodStats month;
  final DriverPeriodStats overall;

  /// Average payout across completed rides that have a payout recorded.
  final double? averagePayout;

  /// Average delivery time from `delivery_duration_seconds`, when recorded.
  final Duration? averageDeliveryTime;

  /// Completed rides with no completion timestamp: counted in Overall only.
  final int ridesWithoutDate;

  /// Oldest → newest, one entry per local calendar day (ending today).
  final List<DriverDailyPoint> last7Days;

  const DriverAnalyticsSummary({
    required this.today,
    required this.month,
    required this.overall,
    required this.averagePayout,
    required this.averageDeliveryTime,
    required this.ridesWithoutDate,
    required this.last7Days,
  });

  bool get isEmpty => overall.rides == 0;
}

/// Pure aggregation of a driver's completed rides. Kept free of Firebase
/// queries so it can be unit tested with plain maps.
class DriverAnalyticsCalculator {
  static const Set<String> completedStatuses = {'completed', 'delivered'};

  static bool isCompleted(Map<String, dynamic> data) =>
      completedStatuses.contains((data['status'] ?? '').toString().toLowerCase().trim());

  static DateTime? parseDate(dynamic raw) {
    if (raw == null) return null;
    if (raw is Timestamp) return raw.toDate();
    if (raw is DateTime) return raw.toLocal();
    if (raw is int) return DateTime.fromMillisecondsSinceEpoch(raw);
    if (raw is Map && raw['seconds'] is num) {
      return DateTime.fromMillisecondsSinceEpoch((raw['seconds'] as num).toInt() * 1000);
    }
    if (raw is String && raw.trim().isNotEmpty) {
      return DateTime.tryParse(raw.trim())?.toLocal();
    }
    return null;
  }

  static double? parseAmount(dynamic raw) {
    double? value;
    if (raw is num) {
      value = raw.toDouble();
    } else if (raw is String) {
      value = double.tryParse(raw.replaceAll(',', '').replaceAll(RegExp(r'[^0-9.]'), ''));
    }
    if (value == null || value.isNaN || value <= 0) return null;
    return value;
  }

  /// Driver payout fields written on the shared order mirrors.
  static double? _orderPayout(Map<String, dynamic> d) =>
      parseAmount(d['driver_fare']) ??
      parseAmount(d['driverFare']) ??
      parseAmount(d['assigned_fare']) ??
      parseAmount(d['driver_accepted_fare']);

  /// On the driver's own ReceivedOffers doc the broker's offer is `fare`.
  static double? _offerPayout(Map<String, dynamic> d) =>
      _orderPayout(d) ?? parseAmount(d['fare']);

  static String _key(Map<String, dynamic> d) =>
      (d['order_id'] ?? d['orderId'] ?? d['id'] ?? '').toString().trim();

  /// Merges the driver's `ReceivedOffers` docs and the root `Orders` docs
  /// assigned to them into one record per order ID, keeping only rides that
  /// either source marks completed.
  static List<DriverCompletedRide> mergeCompletedRides({
    required List<Map<String, dynamic>> receivedOffers,
    required List<Map<String, dynamic>> assignedOrders,
  }) {
    final Map<String, Map<String, dynamic>> offers = {};
    for (final o in receivedOffers) {
      final k = _key(o);
      if (k.isEmpty) continue;
      // Several offers can exist for one order (re-offers); prefer a completed one.
      if (!offers.containsKey(k) || (isCompleted(o) && !isCompleted(offers[k]!))) {
        offers[k] = o;
      }
    }
    final Map<String, Map<String, dynamic>> orders = {
      for (final o in assignedOrders)
        if (_key(o).isNotEmpty) _key(o): o,
    };

    final rides = <DriverCompletedRide>[];
    for (final k in {...offers.keys, ...orders.keys}) {
      final offer = offers[k];
      final order = orders[k];
      final completed =
          (offer != null && isCompleted(offer)) || (order != null && isCompleted(order));
      if (!completed) continue;

      final completedAt = parseDate(order?['completed_at']) ?? parseDate(offer?['completed_at']);
      final payout = (offer != null ? _offerPayout(offer) : null) ??
          (order != null ? _orderPayout(order) : null);
      final rawDuration = order?['delivery_duration_seconds'] ?? offer?['delivery_duration_seconds'];
      final duration = rawDuration is num && rawDuration > 0 ? rawDuration.toInt() : null;

      rides.add(DriverCompletedRide(
        orderId: k,
        completedAt: completedAt,
        payout: payout,
        durationSeconds: duration,
      ));
    }
    return rides;
  }

  static DriverAnalyticsSummary summarize(List<DriverCompletedRide> rides, DateTime now) {
    final local = now.toLocal();
    final todayStart = DateTime(local.year, local.month, local.day);
    final tomorrowStart = DateTime(local.year, local.month, local.day + 1);
    final monthStart = DateTime(local.year, local.month, 1);
    final nextMonthStart = DateTime(local.year, local.month + 1, 1);

    DriverPeriodStats statsFor(Iterable<DriverCompletedRide> list) {
      int rides = 0, missing = 0;
      double earnings = 0;
      for (final r in list) {
        rides++;
        if (r.payout == null) {
          missing++;
        } else {
          earnings += r.payout!;
        }
      }
      return DriverPeriodStats(rides: rides, earnings: earnings, ridesWithoutPayout: missing);
    }

    bool inRange(DateTime? t, DateTime start, DateTime end) =>
        t != null && !t.isBefore(start) && t.isBefore(end);

    final paid = rides.where((r) => r.payout != null).toList();
    final durations = rides.where((r) => r.durationSeconds != null).toList();

    final days = <DriverDailyPoint>[];
    for (int i = 6; i >= 0; i--) {
      final start = DateTime(local.year, local.month, local.day - i);
      final end = DateTime(local.year, local.month, local.day - i + 1);
      final s = statsFor(rides.where((r) => inRange(r.completedAt, start, end)));
      days.add(DriverDailyPoint(start, s.rides, s.earnings));
    }

    return DriverAnalyticsSummary(
      today: statsFor(rides.where((r) => inRange(r.completedAt, todayStart, tomorrowStart))),
      month: statsFor(rides.where((r) => inRange(r.completedAt, monthStart, nextMonthStart))),
      overall: statsFor(rides),
      averagePayout: paid.isEmpty
          ? null
          : paid.fold<double>(0, (total, r) => total + r.payout!) / paid.length,
      averageDeliveryTime: durations.isEmpty
          ? null
          : Duration(
              seconds: durations.fold<int>(0, (total, r) => total + r.durationSeconds!) ~/
                  durations.length),
      ridesWithoutDate: rides.where((r) => r.completedAt == null).length,
      last7Days: days,
    );
  }
}
