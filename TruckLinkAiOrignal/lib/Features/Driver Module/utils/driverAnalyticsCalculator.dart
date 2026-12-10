import 'package:cloud_firestore/cloud_firestore.dart';

/// Lifecycle bucket of an order from the driver's point of view.
enum DriverOrderCategory { completed, active, pending, cancelled }

/// One order, de-duplicated across the driver's mirrored records.
class DriverOrderRecord {
  final String orderId;
  final DriverOrderCategory category;

  /// `completed_at` — only meaningful for completed rides.
  final DateTime? completedAt;

  /// When the offer reached the driver (`created_at` on the offer, or
  /// `driver_offer_sent_at` on the order). Used for non-completed orders.
  final DateTime? offeredAt;

  /// Driver payout set by the broker at assignment (`driver_fare` /
  /// `assigned_fare`, or `fare` on the driver's own offer). Never the
  /// customer fare or the broker quote. Null when no payout was recorded.
  final double? payout;
  final int? durationSeconds;

  const DriverOrderRecord({
    required this.orderId,
    required this.category,
    this.completedAt,
    this.offeredAt,
    this.payout,
    this.durationSeconds,
  });

  bool get isCompleted => category == DriverOrderCategory.completed;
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

  int get paidRides => rides - ridesWithoutPayout;

  /// Average payout per completed ride that has a payout recorded.
  double? get averagePayout => paidRides > 0 ? earnings / paidRides : null;

  bool get hasEarnings => paidRides > 0;
}

/// Non-completed orders whose offer reached the driver in a period.
class DriverStatusCounts {
  final int active;
  final int pending;
  final int cancelled;
  const DriverStatusCounts({this.active = 0, this.pending = 0, this.cancelled = 0});
  int get total => active + pending + cancelled;
}

class DriverTrendPoint {
  /// Start of the day (daily series) or first day of the month (monthly).
  final DateTime start;
  final int rides;
  final double earnings;
  const DriverTrendPoint(this.start, this.rides, this.earnings);
}

class DriverDateAnalytics {
  final DateTime selectedDay;
  final DriverPeriodStats day;
  final DriverPeriodStats month;
  final DriverStatusCounts dayOtherOrders;
  final DriverStatusCounts monthOtherOrders;

  /// One point per calendar day of the selected month.
  final List<DriverTrendPoint> monthDaily;

  /// Six months ending with the selected month, oldest first.
  final List<DriverTrendPoint> sixMonths;

  /// Highest-earning day of the selected month (null when nothing earned).
  final DriverTrendPoint? bestDayOfMonth;

  final DriverPeriodStats overall;
  final Duration? averageDeliveryTime;

  /// Completed rides with no completion timestamp: lifetime totals only.
  final int ridesWithoutDate;

  const DriverDateAnalytics({
    required this.selectedDay,
    required this.day,
    required this.month,
    required this.dayOtherOrders,
    required this.monthOtherOrders,
    required this.monthDaily,
    required this.sixMonths,
    required this.bestDayOfMonth,
    required this.overall,
    required this.averageDeliveryTime,
    required this.ridesWithoutDate,
  });
}

/// Pure aggregation of a driver's orders. Kept free of Firebase queries so it
/// can be unit tested with plain maps.
class DriverAnalyticsCalculator {
  static const Set<String> completedStatuses = {'completed', 'delivered'};
  static const Set<String> cancelledStatuses = {
    'rejected_by_driver',
    'driver_rejected',
    'cancelled',
    'rejected',
  };
  static const Set<String> activeStatuses = {
    'accepted_by_driver',
    'accepted',
    'driver_assigned',
    'arrived_at_pickup',
    'picked_up',
    'heading_to_drop',
    'started',
    'in_transit',
    'in_progress',
  };

  static String _status(Map<String, dynamic>? d) =>
      (d?['status'] ?? '').toString().toLowerCase().trim();

  static bool isCompleted(Map<String, dynamic> data) => completedStatuses.contains(_status(data));

  static DriverOrderCategory categorize(String status) {
    if (completedStatuses.contains(status)) return DriverOrderCategory.completed;
    if (cancelledStatuses.contains(status)) return DriverOrderCategory.cancelled;
    if (activeStatuses.contains(status)) return DriverOrderCategory.active;
    return DriverOrderCategory.pending;
  }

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
  /// assigned to them into one record per order ID. An order counts as
  /// completed if either source says so; otherwise the driver's own offer
  /// status wins (same precedence as DriverOffersCubit).
  static List<DriverOrderRecord> mergeOrders({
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

    final records = <DriverOrderRecord>[];
    for (final k in {...offers.keys, ...orders.keys}) {
      final offer = offers[k];
      final order = orders[k];
      final completed =
          (offer != null && isCompleted(offer)) || (order != null && isCompleted(order));
      final status = offer != null && _status(offer).isNotEmpty ? _status(offer) : _status(order);
      final category = completed ? DriverOrderCategory.completed : categorize(status);

      final rawDuration = order?['delivery_duration_seconds'] ?? offer?['delivery_duration_seconds'];
      records.add(DriverOrderRecord(
        orderId: k,
        category: category,
        completedAt: completed
            ? parseDate(order?['completed_at']) ?? parseDate(offer?['completed_at'])
            : null,
        offeredAt: parseDate(offer?['created_at']) ?? parseDate(order?['driver_offer_sent_at']),
        payout: (offer != null ? _offerPayout(offer) : null) ??
            (order != null ? _orderPayout(order) : null),
        durationSeconds: rawDuration is num && rawDuration > 0 ? rawDuration.toInt() : null,
      ));
    }
    return records;
  }

  static DateTime dayStart(DateTime d) {
    final l = d.toLocal();
    return DateTime(l.year, l.month, l.day);
  }

  static bool _inRange(DateTime? t, DateTime start, DateTime end) =>
      t != null && !t.isBefore(start) && t.isBefore(end);

  static DriverPeriodStats statsFor(Iterable<DriverOrderRecord> completed) {
    int rides = 0, missing = 0;
    double earnings = 0;
    for (final r in completed) {
      rides++;
      if (r.payout == null) {
        missing++;
      } else {
        earnings += r.payout!;
      }
    }
    return DriverPeriodStats(rides: rides, earnings: earnings, ridesWithoutPayout: missing);
  }

  static DriverStatusCounts _otherCounts(Iterable<DriverOrderRecord> records) {
    int active = 0, pending = 0, cancelled = 0;
    for (final r in records) {
      switch (r.category) {
        case DriverOrderCategory.active:
          active++;
        case DriverOrderCategory.pending:
          pending++;
        case DriverOrderCategory.cancelled:
          cancelled++;
        case DriverOrderCategory.completed:
          break;
      }
    }
    return DriverStatusCounts(active: active, pending: pending, cancelled: cancelled);
  }

  /// Statistics for [selected] (a local calendar day) and its month.
  /// Completed rides are bucketed by `completed_at`; other orders by the
  /// date the offer reached the driver.
  static DriverDateAnalytics forDate(List<DriverOrderRecord> records, DateTime selected) {
    final day = dayStart(selected);
    final nextDay = DateTime(day.year, day.month, day.day + 1);
    final monthStart = DateTime(day.year, day.month, 1);
    final nextMonth = DateTime(day.year, day.month + 1, 1);

    final completed = records.where((r) => r.isCompleted).toList();
    final others = records.where((r) => !r.isCompleted).toList();

    DriverPeriodStats completedIn(DateTime start, DateTime end) =>
        statsFor(completed.where((r) => _inRange(r.completedAt, start, end)));

    final daysInMonth = DateTime(day.year, day.month + 1, 0).day;
    final monthDaily = <DriverTrendPoint>[];
    for (int d = 1; d <= daysInMonth; d++) {
      final start = DateTime(day.year, day.month, d);
      final s = completedIn(start, DateTime(day.year, day.month, d + 1));
      monthDaily.add(DriverTrendPoint(start, s.rides, s.earnings));
    }

    final sixMonths = <DriverTrendPoint>[];
    for (int i = 5; i >= 0; i--) {
      final start = DateTime(day.year, day.month - i, 1);
      final s = completedIn(start, DateTime(start.year, start.month + 1, 1));
      sixMonths.add(DriverTrendPoint(start, s.rides, s.earnings));
    }

    DriverTrendPoint? best;
    for (final p in monthDaily) {
      if (p.earnings > 0 && (best == null || p.earnings > best.earnings)) best = p;
    }

    final durations = completed.where((r) => r.durationSeconds != null).toList();

    return DriverDateAnalytics(
      selectedDay: day,
      day: completedIn(day, nextDay),
      month: completedIn(monthStart, nextMonth),
      dayOtherOrders: _otherCounts(others.where((r) => _inRange(r.offeredAt, day, nextDay))),
      monthOtherOrders:
          _otherCounts(others.where((r) => _inRange(r.offeredAt, monthStart, nextMonth))),
      monthDaily: monthDaily,
      sixMonths: sixMonths,
      bestDayOfMonth: best,
      overall: statsFor(completed),
      averageDeliveryTime: durations.isEmpty
          ? null
          : Duration(
              seconds: durations.fold<int>(0, (total, r) => total + r.durationSeconds!) ~/
                  durations.length),
      ridesWithoutDate: completed.where((r) => r.completedAt == null).length,
    );
  }
}
