// lib/Core/Services/brokerStatsService.dart
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';

/// BrokerStatsService
///
/// Shared, idempotent service for managing Broker performance metrics and
/// machine learning data readiness (Phase 2.1, 2.2, Phase 5).
///
/// Metric definitions:
/// - total_requests: Total initial shipment requests directed to this broker.
/// - accepted_requests: Requests accepted by broker (either directly or after quote).
/// - cancelled_requests: Requests rejected by broker, cancelled by shipper, or aborted.
/// - completed_requests: Successfully delivered shipments (cargo reached dropoff).
///
/// Rates (0.0 to 100.0%):
/// - acceptance_rate = (accepted_requests / total_requests) * 100
/// - cancellation_rate = (cancelled_requests / total_requests) * 100
/// - completion_rate = (completed_requests / accepted_requests) * 100
///
/// Guards against double counting using per-order flags:
/// - order.accepted_counted == true
/// - order.completed_counted == true
/// - order.cancelled_counted == true
/// - order.total_counted == true
class BrokerStatsService {
  static final BrokerStatsService _instance = BrokerStatsService._internal();
  factory BrokerStatsService() => _instance;
  BrokerStatsService._internal();

  final FirebaseFirestore _firestore = FirebaseFirestore.instance;

  /// Recalculates rates from base counters, guaranteeing all rates stay within [0.0, 100.0].
  static Map<String, dynamic> computeRates({
    required int total,
    required int accepted,
    required int cancelled,
    required int completed,
  }) {
    final int safeTotal = total < 0 ? 0 : total;
    final int safeAccepted = accepted < 0 ? 0 : accepted;
    final int safeCancelled = cancelled < 0 ? 0 : cancelled;
    final int safeCompleted = completed < 0 ? 0 : completed;

    final int effectiveTotal = safeTotal < safeAccepted ? safeAccepted : safeTotal;
    final int boundedAccepted =
        effectiveTotal > 0 ? safeAccepted.clamp(0, effectiveTotal) : 0;
    final int boundedCancelled =
        effectiveTotal > 0 ? safeCancelled.clamp(0, effectiveTotal) : 0;
    final int effectiveAcceptedForCompletion =
        boundedAccepted < safeCompleted ? safeCompleted : boundedAccepted;

    final double acceptanceRate = effectiveTotal > 0
        ? double.parse(((boundedAccepted / effectiveTotal) * 100.0).toStringAsFixed(1))
            .clamp(0.0, 100.0)
        : 0.0;
    final double cancellationRate = effectiveTotal > 0
        ? double.parse(((boundedCancelled / effectiveTotal) * 100.0).toStringAsFixed(1))
            .clamp(0.0, 100.0)
        : 0.0;
    final double completionRate = effectiveAcceptedForCompletion > 0
        ? double.parse(((safeCompleted.clamp(0, effectiveAcceptedForCompletion) /
                    effectiveAcceptedForCompletion) *
                100.0)
            .toStringAsFixed(1))
            .clamp(0.0, 100.0)
        : 0.0;

    return {
      'total_requests': effectiveTotal,
      'accepted_requests': boundedAccepted,
      'cancelled_requests': boundedCancelled,
      'completed_requests': safeCompleted,
      'total_orders_completed': safeCompleted,
      'acceptance_rate': acceptanceRate,
      'cancellation_rate': cancellationRate,
      'completion_rate': completionRate,
    };
  }

  /// Recomputes and repairs broker counters/rates from unique IncomingRequests documents.
  Future<Map<String, dynamic>?> recomputeFromIncomingRequests(String brokerId) async {
    if (brokerId.isEmpty) return null;
    try {
      final snap = await _firestore
          .collection('Broker')
          .doc(brokerId)
          .collection('IncomingRequests')
          .get();

      final int total = snap.docs.length;
      int accepted = 0;
      int completed = 0;
      int cancelled = 0;

      for (final doc in snap.docs) {
        final d = doc.data();
        final s = (d['status'] ?? '').toString().trim().toLowerCase();
        if (s == 'completed' || s == 'delivered') {
          completed++;
          accepted++;
        } else if (s == 'accepted' ||
            s == 'driver_offer_sent' ||
            s == 'accepted_by_driver' ||
            s == 'in_transit' ||
            s == 'in_progress' ||
            s == 'arrived_at_pickup' ||
            s == 'heading_to_drop') {
          accepted++;
        } else if (s == 'rejected' || s == 'cancelled') {
          cancelled++;
        }
      }

      final rates = computeRates(
        total: total,
        accepted: accepted,
        cancelled: cancelled,
        completed: completed,
      );

      await _firestore.collection('Broker').doc(brokerId).set({
        ...rates,
        'broker_id': brokerId,
        'updated_at': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));

      return rates;
    } catch (e) {
      debugPrint('[BrokerStatsService] recomputeFromIncomingRequests error: $e');
      return null;
    }
  }

  /// Atomically increments accepted_requests if not already counted for [orderId].
  Future<void> recordAcceptedRequest({
    required String brokerId,
    required String orderId,
  }) async {
    if (brokerId.isEmpty || orderId.isEmpty) return;

    try {
      final orderRef = _firestore.collection('Orders').doc(orderId);
      final brokerRef = _firestore.collection('Broker').doc(brokerId);

      await _firestore.runTransaction((txn) async {
        final orderSnap = await txn.get(orderRef);
        final orderData = orderSnap.data() ?? {};

        // Guard: idempotent check
        if (orderData['accepted_counted'] == true) {
          debugPrint('[BrokerStatsService] Order $orderId already marked accepted_counted.');
          return;
        }

        final brokerSnap = await txn.get(brokerRef);
        final brokerData = brokerSnap.data() ?? {};

        final int total = (brokerData['total_requests'] as num?)?.toInt() ?? 0;
        final int accepted = ((brokerData['accepted_requests'] as num?)?.toInt() ?? 0) + 1;
        final int cancelled = (brokerData['cancelled_requests'] as num?)?.toInt() ?? 0;
        final int completed = (brokerData['completed_requests'] as num?)?.toInt() ?? 0;

        final rates = computeRates(
          total: total,
          accepted: accepted,
          cancelled: cancelled,
          completed: completed,
        );

        txn.set(brokerRef, {
          ...rates,
          'broker_id': brokerId,
          'updated_at': FieldValue.serverTimestamp(),
        }, SetOptions(merge: true));

        // Mark flag on Order doc
        txn.set(orderRef, {
          'accepted_counted': true,
          'updated_at': FieldValue.serverTimestamp(),
        }, SetOptions(merge: true));
      });
    } catch (e) {
      debugPrint('[BrokerStatsService] recordAcceptedRequest error: $e');
    }
  }

  /// Atomically increments completed_requests if not already counted for [orderId].
  /// Also updates Phase 5 item_type_counts on the Broker doc.
  Future<void> recordCompletedRequest({
    required String brokerId,
    required String orderId,
    String? itemType,
  }) async {
    if (brokerId.isEmpty || orderId.isEmpty) return;

    try {
      final orderRef = _firestore.collection('Orders').doc(orderId);
      final brokerRef = _firestore.collection('Broker').doc(brokerId);

      await _firestore.runTransaction((txn) async {
        final orderSnap = await txn.get(orderRef);
        final orderData = orderSnap.data() ?? {};

        // Guard: idempotent check prevents double counting
        if (orderData['completed_counted'] == true) {
          debugPrint('[BrokerStatsService] Order $orderId already marked completed_counted.');
          return;
        }

        final brokerSnap = await txn.get(brokerRef);
        final brokerData = brokerSnap.data() ?? {};

        final int total = (brokerData['total_requests'] as num?)?.toInt() ?? 0;
        final int accepted = (brokerData['accepted_requests'] as num?)?.toInt() ?? 0;
        final int cancelled = (brokerData['cancelled_requests'] as num?)?.toInt() ?? 0;
        final int completed = ((brokerData['completed_requests'] as num?)?.toInt() ?? 0) + 1;

        final rates = computeRates(
          total: total,
          accepted: accepted,
          cancelled: cancelled,
          completed: completed,
        );

        // Phase 5: Maintain item_type_counts map { "iron": 12, "cement": 3 }
        final resolvedItemType = (itemType ?? orderData['itemType'] ?? orderData['item_type'] ?? '').toString().trim().toLowerCase();
        Map<String, dynamic> itemTypeCounts = Map<String, dynamic>.from(brokerData['item_type_counts'] ?? {});
        if (resolvedItemType.isNotEmpty) {
          final int currentItemCount = (itemTypeCounts[resolvedItemType] as num?)?.toInt() ?? 0;
          itemTypeCounts[resolvedItemType] = currentItemCount + 1;
        }

        txn.set(brokerRef, {
          ...rates,
          'item_type_counts': itemTypeCounts,
          'broker_id': brokerId,
          'updated_at': FieldValue.serverTimestamp(),
        }, SetOptions(merge: true));

        // Mark flag on Order doc
        txn.set(orderRef, {
          'completed_counted': true,
          'updated_at': FieldValue.serverTimestamp(),
        }, SetOptions(merge: true));
      });
    } catch (e) {
      debugPrint('[BrokerStatsService] recordCompletedRequest error: $e');
    }
  }

  /// Atomically increments cancelled_requests if not already counted for [orderId].
  Future<void> recordCancelledRequest({
    required String brokerId,
    required String orderId,
    String? reason,
  }) async {
    if (brokerId.isEmpty || orderId.isEmpty) return;

    try {
      final orderRef = _firestore.collection('Orders').doc(orderId);
      final brokerRef = _firestore.collection('Broker').doc(brokerId);

      await _firestore.runTransaction((txn) async {
        final orderSnap = await txn.get(orderRef);
        final orderData = orderSnap.data() ?? {};

        if (orderData['cancelled_counted'] == true) {
          debugPrint('[BrokerStatsService] Order $orderId already marked cancelled_counted.');
          return;
        }

        final brokerSnap = await txn.get(brokerRef);
        final brokerData = brokerSnap.data() ?? {};

        final int total = (brokerData['total_requests'] as num?)?.toInt() ?? 0;
        final int accepted = (brokerData['accepted_requests'] as num?)?.toInt() ?? 0;
        final int cancelled = ((brokerData['cancelled_requests'] as num?)?.toInt() ?? 0) + 1;
        final int completed = (brokerData['completed_requests'] as num?)?.toInt() ?? 0;

        final rates = computeRates(
          total: total,
          accepted: accepted,
          cancelled: cancelled,
          completed: completed,
        );

        txn.set(brokerRef, {
          ...rates,
          'broker_id': brokerId,
          'updated_at': FieldValue.serverTimestamp(),
        }, SetOptions(merge: true));

        txn.set(orderRef, {
          'cancelled_counted': true,
          'cancel_reason': reason ?? 'cancelled',
          'updated_at': FieldValue.serverTimestamp(),
        }, SetOptions(merge: true));
      });
    } catch (e) {
      debugPrint('[BrokerStatsService] recordCancelledRequest error: $e');
    }
  }

  DateTime? _parseTimestamp(dynamic raw) {
    if (raw == null) return null;
    if (raw is Timestamp) return raw.toDate();
    if (raw is DateTime) return raw;
    if (raw is int) return DateTime.fromMillisecondsSinceEpoch(raw);
    if (raw is String && raw.trim().isNotEmpty) {
      return DateTime.tryParse(raw.trim());
    }
    return null;
  }

  /// Records actual elapsed response duration (in seconds) between request creation
  /// and Broker accept/reject action, updating live response-time aggregates atomically.
  Future<void> recordResponseDuration({
    required String brokerId,
    required String orderId,
    dynamic requestCreatedAt,
  }) async {
    if (brokerId.isEmpty || orderId.isEmpty) return;

    try {
      final orderRef = _firestore.collection('Orders').doc(orderId);
      final incomingRef = _firestore
          .collection('Broker')
          .doc(brokerId)
          .collection('IncomingRequests')
          .doc(orderId);
      final brokerRef = _firestore.collection('Broker').doc(brokerId);

      await _firestore.runTransaction((txn) async {
        final orderSnap = await txn.get(orderRef);
        final orderData = orderSnap.data() ?? {};

        if (orderData['response_time_recorded'] == true) {
          return;
        }

        DateTime? createdAt = _parseTimestamp(
          requestCreatedAt ??
              orderData['created_at'] ??
              orderData['createdAt'],
        );

        if (createdAt == null) {
          final incomingSnap = await txn.get(incomingRef);
          final incomingData = incomingSnap.data() ?? {};
          createdAt = _parseTimestamp(
            incomingData['created_at'] ?? incomingData['createdAt'],
          );
        }

        if (createdAt == null) return;

        final int elapsedSeconds =
            DateTime.now().difference(createdAt).inSeconds.clamp(1, 7 * 86400);

        final brokerSnap = await txn.get(brokerRef);
        final brokerData = brokerSnap.data() ?? {};

        final int prevCount =
            (brokerData['response_time_count'] as num?)?.toInt() ?? 0;
        final int prevTotalSec =
            (brokerData['response_time_total_seconds'] as num?)?.toInt() ?? 0;

        final int newCount = prevCount + 1;
        final int newTotalSec = prevTotalSec + elapsedSeconds;
        final double avgMinutes =
            double.parse(((newTotalSec / newCount) / 60.0).toStringAsFixed(1));
        final double latestMinutes =
            double.parse((elapsedSeconds / 60.0).toStringAsFixed(1));

        txn.set(brokerRef, {
          'response_time_count': newCount,
          'response_time_total_seconds': newTotalSec,
          'last_response_time_seconds': elapsedSeconds,
          'last_response_time_minutes': latestMinutes,
          'avg_response_time_minutes': avgMinutes,
          'response_time_minutes': avgMinutes,
          'response_time_updated_at': FieldValue.serverTimestamp(),
          'updated_at': FieldValue.serverTimestamp(),
        }, SetOptions(merge: true));

        txn.set(orderRef, {
          'response_time_recorded': true,
          'response_duration_seconds': elapsedSeconds,
          'responded_at': FieldValue.serverTimestamp(),
        }, SetOptions(merge: true));
      });
    } catch (e) {
      debugPrint('[BrokerStatsService] recordResponseDuration error: $e');
    }
  }
}
