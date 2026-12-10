import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:trucklinkai_orignal/Core/Services/appLogger.dart';
import 'package:trucklinkai_orignal/Core/Services/notificationService.dart';

/// Why a Shipper cancellation is (not) allowed.
enum ShipperCancelEligibility {
  allowed,
  notOwner,
  driverAssigned,
  alreadyCancelled,
  completed,
  rejected,
}

class ShipperCancelResult {
  final bool success;
  final ShipperCancelEligibility eligibility;
  final String message;
  const ShipperCancelResult(this.success, this.eligibility, this.message);
}

/// Shipper request cancellation: allowed at any stage *before* a driver is
/// assigned (pending, quoted, quote accepted, awaiting driver), never after.
///
/// The authoritative driver-assignment record is `assigned_driver_id` on the
/// root `Orders/{orderId}` document: the Broker sets it when an order is sent
/// to a driver (`driver_offer_sent`) and it is cleared again if that driver
/// rejects (status back to `accepted`). The check runs inside a Firestore
/// transaction on `Orders/{orderId}`; BrokerAssignDriverCubit claims the same
/// document transactionally, so a cancellation and a driver assignment can
/// never both succeed.
class ShipperOrderCancellationService {
  ShipperOrderCancellationService({FirebaseFirestore? firestore, FirebaseAuth? auth})
      : _firestore = firestore ?? FirebaseFirestore.instance,
        _auth = auth ?? FirebaseAuth.instance;

  final FirebaseFirestore _firestore;
  final FirebaseAuth _auth;

  static const String driverAssignedMessage =
      "You can't cancel this request because the driver has already been assigned and is on the way.";

  static const Set<String> _completedStatuses = {'completed', 'delivered'};
  static const Set<String> _cancelledStatuses = {'cancelled', 'canceled'};
  static const Set<String> _rejectedStatuses = {
    'rejected',
    'rejected_by_broker',
    'rejected_by_shipper',
  };

  /// Driver-journey statuses. Normally they always carry an
  /// `assigned_driver_id`; they are blocked even if that field is missing.
  static const Set<String> _driverStageStatuses = {
    'driver_offer_sent',
    'accepted_by_driver',
    'driver_assigned',
    'assigned',
    'arrived_at_pickup',
    'picked_up',
    'heading_to_drop',
    'started',
    'en_route',
    'arrived',
    'in_transit',
    'in_progress',
  };

  static String _str(dynamic v) => (v ?? '').toString().trim();

  /// The driver currently assigned to [order], or empty when none.
  static String assignedDriverId(Map<String, dynamic> order) {
    for (final key in const ['assigned_driver_id', 'assignedDriverId']) {
      final v = _str(order[key]);
      if (v.isNotEmpty && v.toLowerCase() != 'null') return v;
    }
    return '';
  }

  static String ownerUid(Map<String, dynamic> order) =>
      _str(order['userUid'] ?? order['user_uid'] ?? order['user_id'] ?? order['userId']);

  /// Pure eligibility rule shared by the UI and the transaction.
  static ShipperCancelEligibility evaluate(Map<String, dynamic> order, {required String uid}) {
    final owner = ownerUid(order);
    if (uid.isEmpty || (owner.isNotEmpty && owner != uid)) return ShipperCancelEligibility.notOwner;

    final status = _str(order['status']).toLowerCase();
    if (_cancelledStatuses.contains(status)) return ShipperCancelEligibility.alreadyCancelled;
    if (_completedStatuses.contains(status)) return ShipperCancelEligibility.completed;
    if (_rejectedStatuses.contains(status)) return ShipperCancelEligibility.rejected;
    if (assignedDriverId(order).isNotEmpty || _driverStageStatuses.contains(status)) {
      return ShipperCancelEligibility.driverAssigned;
    }
    return ShipperCancelEligibility.allowed;
  }

  static String messageFor(ShipperCancelEligibility e) {
    switch (e) {
      case ShipperCancelEligibility.allowed:
        return 'Shipment request cancelled.';
      case ShipperCancelEligibility.notOwner:
        return 'You can only cancel your own shipment requests.';
      case ShipperCancelEligibility.driverAssigned:
        return driverAssignedMessage;
      case ShipperCancelEligibility.alreadyCancelled:
        return 'This request has already been cancelled.';
      case ShipperCancelEligibility.completed:
        return 'This shipment is already completed and cannot be cancelled.';
      case ShipperCancelEligibility.rejected:
        return 'This request is already closed and cannot be cancelled.';
    }
  }

  /// The customer fare the Broker sees as credited for this order (the
  /// "Customer Agreed Fare" in Shipment Financials). It only exists once the
  /// Shipper accepted the quotation; otherwise null — nothing to reverse.
  static double? creditedAmount(Map<String, dynamic> order) {
    if (_str(order['shipper_decision']).toLowerCase() != 'accepted') return null;
    for (final key in const ['customer_fare', 'customerFare', 'accepted_fare']) {
      final raw = order[key];
      final v = raw is num ? raw.toDouble() : double.tryParse(_str(raw).replaceAll(',', ''));
      if (v != null && v > 0) return v;
    }
    return null;
  }

  /// Cancels [orderId] for the signed-in Shipper. All mirrors (root order,
  /// Shipper request, Broker incoming request) are written in the same
  /// transaction, keyed by the same order ID. Re-running it is safe: a second
  /// call sees `cancelled` and changes nothing.
  Future<ShipperCancelResult> cancelRequest(String orderId) async {
    final uid = _auth.currentUser?.uid ?? '';
    if (uid.isEmpty || orderId.isEmpty) {
      return const ShipperCancelResult(
          false, ShipperCancelEligibility.notOwner, 'Session expired. Please log in again.');
    }

    final orderRef = _firestore.collection('Orders').doc(orderId);
    final userReqRef = _firestore.collection('User').doc(uid).collection('Requests').doc(orderId);

    String brokerId = '';
    String orderNo = orderId;
    String shipperName = '';

    try {
      final eligibility = await _firestore.runTransaction<ShipperCancelEligibility>((txn) async {
        final orderSnap = await txn.get(orderRef);
        final userSnap = await txn.get(userReqRef);
        if (!userSnap.exists) return ShipperCancelEligibility.notOwner;

        // Root Orders is authoritative (driver assignment is written there);
        // the Shipper's own request doc proves ownership and fills gaps.
        final Map<String, dynamic> merged = {
          ...?userSnap.data(),
          ...?orderSnap.data(),
        };
        final userData = userSnap.data() ?? {};
        final ownerFromRequest = ownerUid(userData);
        if (ownerFromRequest.isNotEmpty && ownerFromRequest != uid) {
          return ShipperCancelEligibility.notOwner;
        }
        if (ownerUid(merged).isEmpty) merged['userUid'] = uid;

        // A stale Shipper mirror must not hide an assignment on the root
        // order, and vice versa: check both.
        final rootResult = evaluate(merged, uid: uid);
        final mirrorResult = evaluate({...userData, 'userUid': uid}, uid: uid);
        final result = rootResult != ShipperCancelEligibility.allowed ? rootResult : mirrorResult;
        if (result != ShipperCancelEligibility.allowed) return result;

        brokerId = _str(merged['brokerId'] ?? merged['broker_id']);
        orderNo = _str(merged['orderNo'] ?? orderId);
        shipperName = _str(merged['shipper_name'] ?? merged['userName']);
        final previousStatus = _str(merged['status']).toLowerCase();
        final credited = creditedAmount(merged);

        final Map<String, dynamic> payload = {
          'status': 'cancelled',
          'cancelled_by': 'shipper',
          'cancelled_by_uid': uid,
          'cancellation_reason': 'Cancelled by Shipper',
          'cancelled_at': FieldValue.serverTimestamp(),
          'status_before_cancellation': previousStatus.isEmpty ? 'pending' : previousStatus,
          'updated_at': FieldValue.serverTimestamp(),
          // Reversal of the fare the Broker saw as credited. customer_fare is
          // left untouched so the original credit stays on record.
          'credit_reversal_amount': ?credited,
          if (credited != null) 'credit_reversal_reason': 'Order Cancellation Reversal',
          if (credited != null) 'credit_reversed_at': FieldValue.serverTimestamp(),
        };

        if (orderSnap.exists) txn.set(orderRef, payload, SetOptions(merge: true));
        txn.set(userReqRef, payload, SetOptions(merge: true));
        if (brokerId.isNotEmpty) {
          txn.set(
            _firestore.collection('Broker').doc(brokerId).collection('IncomingRequests').doc(orderId),
            payload,
            SetOptions(merge: true),
          );
        }
        return ShipperCancelEligibility.allowed;
      });

      if (eligibility != ShipperCancelEligibility.allowed) {
        return ShipperCancelResult(false, eligibility, messageFor(eligibility));
      }
    } catch (e, stack) {
      AppLogger.error('Shipper cancellation failed', e, stack, 'ShipperOrderCancellationService');
      return const ShipperCancelResult(
          false, ShipperCancelEligibility.allowed, 'Could not cancel the request. Please try again.');
    }

    // Notify the Broker (best-effort; deterministic ID prevents duplicates).
    if (brokerId.isNotEmpty) {
      try {
        await NotificationService().sendNotification(
          targetCollection: 'Broker',
          recipientId: brokerId,
          type: NotificationTypes.requestCancelled,
          title: 'Request Cancelled by Shipper',
          body: '${shipperName.isNotEmpty ? 'Shipper $shipperName' : 'The shipper'} cancelled Order #$orderNo.',
          notificationId: 'req_cancel_${orderId}_$uid',
          orderId: orderId,
          orderNo: orderNo,
          senderId: uid,
          senderName: shipperName.isNotEmpty ? shipperName : null,
          receiverRole: 'Broker',
        );
      } catch (e, stack) {
        AppLogger.error('Failed to notify broker of cancellation', e, stack, 'ShipperOrderCancellationService');
      }
    }

    return const ShipperCancelResult(true, ShipperCancelEligibility.allowed, 'Shipment request cancelled.');
  }
}
