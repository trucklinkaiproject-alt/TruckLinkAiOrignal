// lib/Core/Services/reviewService.dart
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:trucklinkai_orignal/Core/Services/notificationService.dart';

class ReviewService {
  static final ReviewService _instance = ReviewService._internal();
  factory ReviewService() => _instance;
  ReviewService._internal();

  final FirebaseFirestore _firestore = FirebaseFirestore.instance;

  /// Checks deterministic review documents in Firestore for an order/user pair
  /// so historical and newly submitted reviews remain reliably detected across refreshes/re-logins.
  Future<Map<String, bool>> getUserOrderReviewStatus({
    required String orderId,
    required String userId,
    String? brokerId,
    String? driverId,
  }) async {
    bool brokerReviewed = false;
    bool driverReviewed = false;
    if (orderId.isEmpty || userId.isEmpty) {
      return {'brokerReviewed': false, 'driverReviewed': false};
    }

    try {
      final bId = (brokerId ?? '').trim();
      final dId = (driverId ?? '').trim();

      if (bId.isNotEmpty) {
        final bRevId = "review_order_${orderId}_user_${userId}_broker_$bId";
        final snaps = await Future.wait([
          _firestore.collection("Reviews").doc(bRevId).get(),
          _firestore.collection("Broker").doc(bId).collection("Reviews").doc(bRevId).get(),
        ]);
        brokerReviewed = snaps[0].exists || snaps[1].exists;
      }

      if (dId.isNotEmpty) {
        final dRevId = "review_order_${orderId}_user_${userId}_driver_$dId";
        final snaps = await Future.wait([
          _firestore.collection("Reviews").doc(dRevId).get(),
          _firestore.collection("Driver").doc(dId).collection("Reviews").doc(dRevId).get(),
        ]);
        driverReviewed = snaps[0].exists || snaps[1].exists;
      }
    } catch (e) {
      debugPrint("ReviewService getUserOrderReviewStatus error: $e");
    }

    return {
      'brokerReviewed': brokerReviewed,
      'driverReviewed': driverReviewed,
    };
  }

  Future<bool> _verifyOrderReviewEligibility({
    required String orderId,
    required String reviewerId,
    required String reviewerRole,
  }) async {
    final authUid = FirebaseAuth.instance.currentUser?.uid;
    if (authUid == null || authUid != reviewerId) {
      debugPrint("ReviewService: Reviewer UID mismatch or unauthenticated.");
      return false;
    }

    final orderSnap = await _firestore.collection("Orders").doc(orderId).get();
    if (!orderSnap.exists) {
      debugPrint("ReviewService: Order #$orderId does not exist.");
      return false;
    }

    final oData = orderSnap.data() ?? {};
    final status = (oData['status'] ?? '').toString().trim().toLowerCase();
    if (status != 'completed' && status != 'delivered') {
      debugPrint("ReviewService: Order #$orderId is not completed (status=$status).");
      return false;
    }

    if (reviewerRole == 'user') {
      final orderUserId = (oData['user_id'] ??
              oData['userId'] ??
              oData['user_uid'] ??
              oData['userUid'] ??
              '')
          .toString();
      return orderUserId == reviewerId;
    }
    if (reviewerRole == 'broker') {
      final orderBrokerId = (oData['broker_id'] ?? oData['brokerId'] ?? '').toString();
      return orderBrokerId == reviewerId;
    }
    return false;
  }

  /// Submits a review for a Broker by a User.
  /// Enforces unique review per order (deterministic ID: review_order_{orderId}_user_{userId}_broker_{brokerId}).
  /// Atomically checks uniqueness and recomputes Broker rating aggregates.
  Future<bool> submitBrokerReview({
    required String orderId,
    required String brokerId,
    required String userId,
    required String userName,
    required double rating,
    required String comment,
  }) async {
    if (orderId.isEmpty || brokerId.isEmpty || userId.isEmpty) {
      debugPrint("ReviewService: Invalid arguments for submitBrokerReview");
      return false;
    }

    try {
      final eligible = await _verifyOrderReviewEligibility(
        orderId: orderId,
        reviewerId: userId,
        reviewerRole: 'user',
      );
      if (!eligible) return false;

      final String reviewDocId = "review_order_${orderId}_user_${userId}_broker_$brokerId";
      final reviewRef = _firestore
          .collection("Broker")
          .doc(brokerId)
          .collection("Reviews")
          .doc(reviewDocId);
      final rootReviewRef = _firestore.collection("Reviews").doc(reviewDocId);
      final brokerRef = _firestore.collection("Broker").doc(brokerId);
      final orderRef = _firestore.collection("Orders").doc(orderId);

      final brokerSnap = await brokerRef.get();
      final brokerName = (brokerSnap.data()?['companyName'] ??
              brokerSnap.data()?['company_name'] ??
              brokerSnap.data()?['name'] ??
              '')
          .toString();

      final reviewData = {
        'review_id': reviewDocId,
        'order_id': orderId,
        'reviewer_id': userId,
        'reviewer_name': userName,
        'reviewer_role': 'user',
        'reviewee_id': brokerId,
        if (brokerName.isNotEmpty) 'reviewee_name': brokerName,
        'reviewee_role': 'broker',
        'rating': rating,
        'comment': comment.trim(),
        'created_at': FieldValue.serverTimestamp(),
      };

      // 1. Atomic duplicate-safe write using Firestore transaction
      bool alreadySubmitted = false;
      await _firestore.runTransaction((txn) async {
        final existingSub = await txn.get(reviewRef);
        final existingRoot = await txn.get(rootReviewRef);
        if (existingSub.exists || existingRoot.exists) {
          alreadySubmitted = true;
          return;
        }
        txn.set(reviewRef, reviewData);
        txn.set(rootReviewRef, reviewData);
      });

      if (alreadySubmitted) {
        debugPrint("ReviewService: Broker review already submitted for order #$orderId");
        return false;
      }

      // 2. Recompute exact aggregate from Broker/{brokerId}/Reviews (idempotent)
      final reviewsSnap = await _firestore
          .collection("Broker")
          .doc(brokerId)
          .collection("Reviews")
          .get();

      double newTotalRating = 0.0;
      final int newCount = reviewsSnap.docs.length;
      final Map<String, int> stars = {'star_1': 0, 'star_2': 0, 'star_3': 0, 'star_4': 0, 'star_5': 0};
      for (final d in reviewsSnap.docs) {
        final r = (d.data()['rating'] as num?)?.toDouble() ?? 0.0;
        newTotalRating += r;
        final bucket = r.round().clamp(1, 5);
        stars['star_$bucket'] = (stars['star_$bucket'] ?? 0) + 1;
      }
      final double avgRating = newCount > 0
          ? double.parse((newTotalRating / newCount).toStringAsFixed(1))
          : 0.0;

      await brokerRef.set({
        'rating': avgRating,
        'overall_rating': avgRating,
        'broker_rating': avgRating,
        'rating_sum': newTotalRating,
        'total_reviews': newCount,
        'reviews': newCount,
        'review_count': newCount,
        ...stars,
        'updated_at': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));

      // 3. Update order flags to mark reviewed
      final orderUpdate = {
        'user_reviewed_broker': true,
        'broker_user_rating': rating,
        'updated_at': FieldValue.serverTimestamp(),
      };

      await orderRef.set(orderUpdate, SetOptions(merge: true));

      try {
        await _firestore
            .collection("User")
            .doc(userId)
            .collection("Requests")
            .doc(orderId)
            .set(orderUpdate, SetOptions(merge: true));
      } catch (e) {
        debugPrint("ReviewService: Failed to update User/Requests flag: $e");
      }

      try {
        await _firestore
            .collection("Broker")
            .doc(brokerId)
            .collection("IncomingRequests")
            .doc(orderId)
            .set(orderUpdate, SetOptions(merge: true));
      } catch (e) {
        debugPrint("ReviewService: Failed to update Broker/IncomingRequests flag: $e");
      }

      // 4. Send real-time notification to Broker
      final String notifId = "notif_brk_rev_${orderId}_$userId";
      await NotificationService().sendNotification(
        targetCollection: 'Broker',
        recipientId: brokerId,
        type: NotificationTypes.newReview,
        title: 'New Broker Review',
        body: '$userName rated you $rating stars: "${comment.isNotEmpty ? comment : 'No comment'}"',
        notificationId: notifId,
        orderId: orderId,
        senderId: userId,
        senderName: userName,
        receiverRole: 'Broker',
        additionalData: {
          'rating': rating,
          'comment': comment,
        },
      );

      return true;
    } catch (e) {
      debugPrint("ReviewService submitBrokerReview error: $e");
      return false;
    }
  }

  /// Submits a review for a Driver by either a User or a Broker.
  /// Enforces unique review per order/role (deterministic ID: review_order_{orderId}_{reviewerRole}_{reviewerId}_driver_{driverId}).
  /// Recalculates Driver's overall rating and total review count incrementally (Phase 2.3).
  Future<bool> submitDriverReview({
    required String orderId,
    required String driverId,
    required String reviewerId,
    required String reviewerName,
    required String reviewerRole, // 'user' or 'broker'
    required double rating,
    required String comment,
    String? brokerId,
  }) async {
    if (orderId.isEmpty || driverId.isEmpty || reviewerId.isEmpty) {
      debugPrint("ReviewService: Invalid arguments for submitDriverReview");
      return false;
    }

    try {
      final eligible = await _verifyOrderReviewEligibility(
        orderId: orderId,
        reviewerId: reviewerId,
        reviewerRole: reviewerRole,
      );
      if (!eligible) return false;

      final String reviewDocId = "review_order_${orderId}_${reviewerRole}_${reviewerId}_driver_$driverId";
      final reviewRef = _firestore
          .collection("Driver")
          .doc(driverId)
          .collection("Reviews")
          .doc(reviewDocId);
      final rootReviewRef = _firestore.collection("Reviews").doc(reviewDocId);
      final driverRef = _firestore.collection("Driver").doc(driverId);

      String targetBrokerId = brokerId ?? '';
      String driverName = '';
      try {
        final driverSnap = await driverRef.get();
        final driverData = driverSnap.data() ?? {};
        driverName = (driverData['full_name'] ?? driverData['name'] ?? '').toString();
        if (targetBrokerId.isEmpty) {
          targetBrokerId = (driverData['broker_id'] ?? driverData['brokerId'] ?? '').toString();
        }
      } catch (e) {
        debugPrint("ReviewService: Could not read driver doc: $e");
      }

      final reviewData = {
        'review_id': reviewDocId,
        'order_id': orderId,
        'reviewer_id': reviewerId,
        'reviewer_name': reviewerName,
        'reviewer_role': reviewerRole,
        'reviewee_id': driverId,
        if (driverName.isNotEmpty) 'reviewee_name': driverName,
        'reviewee_role': 'driver',
        'rating': rating,
        'comment': comment.trim(),
        'created_at': FieldValue.serverTimestamp(),
      };

      // 1. Atomic duplicate-safe write using Firestore transaction
      bool alreadySubmitted = false;
      await _firestore.runTransaction((txn) async {
        final existingSub = await txn.get(reviewRef);
        final existingRoot = await txn.get(rootReviewRef);
        if (existingSub.exists || existingRoot.exists) {
          alreadySubmitted = true;
          return;
        }
        txn.set(reviewRef, reviewData);
        txn.set(rootReviewRef, reviewData);
      });

      if (alreadySubmitted) {
        debugPrint("ReviewService: Driver review already submitted by $reviewerRole for order #$orderId");
        return false;
      }

      // 2. Recompute exact aggregate from Driver/{driverId}/Reviews (idempotent)
      final reviewsSnap = await _firestore
          .collection("Driver")
          .doc(driverId)
          .collection("Reviews")
          .get();

      double newTotalRating = 0.0;
      int count = reviewsSnap.docs.length;
      final Map<String, int> stars = {'star_1': 0, 'star_2': 0, 'star_3': 0, 'star_4': 0, 'star_5': 0};
      for (final d in reviewsSnap.docs) {
        final r = (d.data()['rating'] as num?)?.toDouble() ?? 0.0;
        newTotalRating += r;
        final bucket = r.round().clamp(1, 5);
        stars['star_$bucket'] = (stars['star_$bucket'] ?? 0) + 1;
      }
      final double avgRating = count > 0
          ? double.parse((newTotalRating / count).toStringAsFixed(1))
          : 0.0;

      await driverRef.set({
        'driver_rating': avgRating,
        'rating': avgRating,
        'overall_rating': avgRating,
        'rating_sum': newTotalRating,
        'total_reviews': count,
        'reviews': count,
        'review_count': count,
        ...stars,
        'updated_at': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));

      // 3. Sync rating to Broker's DriverNetwork mirror (Phase 2.3)
      if (targetBrokerId.isEmpty) {
        try {
          final orderSnap = await _firestore.collection("Orders").doc(orderId).get();
          targetBrokerId = (orderSnap.data()?['broker_id'] ?? orderSnap.data()?['brokerId'] ?? '').toString();
        } catch (e) {
          debugPrint("ReviewService: Could not resolve brokerId from Orders: $e");
        }
      }

      if (targetBrokerId.isNotEmpty) {
        try {
          await _firestore
              .collection("Broker")
              .doc(targetBrokerId)
              .collection("DriverNetwork")
              .doc(driverId)
              .set({
            'driver_rating': avgRating,
            'rating': avgRating,
            'total_reviews': count,
            'reviews': count,
            'review_count': count,
            'updated_at': FieldValue.serverTimestamp(),
          }, SetOptions(merge: true));
        } catch (e) {
          debugPrint("ReviewService: Failed to sync DriverNetwork rating: $e");
        }
      }

      // 4. Update order flag
      final String flagKey = reviewerRole == 'broker' ? 'broker_reviewed_driver' : 'user_reviewed_driver';
      final orderUpdate = {
        flagKey: true,
        'updated_at': FieldValue.serverTimestamp(),
      };

      await _firestore.collection("Orders").doc(orderId).set(orderUpdate, SetOptions(merge: true));

      if (reviewerRole == 'user') {
        try {
          await _firestore
              .collection("User")
              .doc(reviewerId)
              .collection("Requests")
              .doc(orderId)
              .set(orderUpdate, SetOptions(merge: true));
        } catch (e) {
          debugPrint("ReviewService: Failed to update User/Requests flag: $e");
        }
      } else if (reviewerRole == 'broker') {
        try {
          await _firestore
              .collection("Broker")
              .doc(reviewerId)
              .collection("IncomingRequests")
              .doc(orderId)
              .set(orderUpdate, SetOptions(merge: true));
        } catch (e) {
          debugPrint("ReviewService: Failed to update Broker/IncomingRequests flag: $e");
        }
      }

      // 5. Send notification to Driver
      final String notifId = "notif_drv_rev_${orderId}_$reviewerId";
      await NotificationService().sendNotification(
        targetCollection: 'Driver',
        recipientId: driverId,
        type: NotificationTypes.newReview,
        title: 'New Rating Received',
        body: '$reviewerName rated your trip $rating stars: "${comment.isNotEmpty ? comment : 'Good trip'}"',
        notificationId: notifId,
        orderId: orderId,
        senderId: reviewerId,
        senderName: reviewerName,
        receiverRole: 'Driver',
        additionalData: {
          'rating': rating,
          'comment': comment,
          'reviewer_role': reviewerRole,
        },
      );

      return true;
    } catch (e) {
      debugPrint("ReviewService submitDriverReview error: $e");
      return false;
    }
  }
}
