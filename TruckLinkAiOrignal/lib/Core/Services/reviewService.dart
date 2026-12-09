// lib/Core/Services/reviewService.dart
import 'dart:async';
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

      final List<Future<void>> checks = [];
      if (bId.isNotEmpty) {
        final bRevId = "review_order_${orderId}_user_${userId}_broker_$bId";
        checks.add(Future.wait([
          _firestore.collection("Reviews").doc(bRevId).get(),
          _firestore.collection("Broker").doc(bId).collection("Reviews").doc(bRevId).get(),
        ]).then((snaps) {
          brokerReviewed = snaps[0].exists || snaps[1].exists;
        }));
      }

      if (dId.isNotEmpty) {
        final dRevId = "review_order_${orderId}_user_${userId}_driver_$dId";
        checks.add(Future.wait([
          _firestore.collection("Reviews").doc(dRevId).get(),
          _firestore.collection("Driver").doc(dId).collection("Reviews").doc(dRevId).get(),
        ]).then((snaps) {
          driverReviewed = snaps[0].exists || snaps[1].exists;
        }));
      }

      if (checks.isNotEmpty) {
        await Future.wait(checks);
      }
    } catch (e) {
      debugPrint("ReviewService getUserOrderReviewStatus error: $e");
    }

    return {
      'brokerReviewed': brokerReviewed,
      'driverReviewed': driverReviewed,
    };
  }

  Future<Map<String, dynamic>?> _fetchEligibleOrderData({
    required String orderId,
    required String reviewerId,
    required String reviewerRole,
  }) async {
    final authUid = FirebaseAuth.instance.currentUser?.uid;
    if (authUid == null || authUid != reviewerId) {
      debugPrint("ReviewService: Reviewer UID mismatch or unauthenticated.");
      return null;
    }

    final orderSnap = await _firestore.collection("Orders").doc(orderId).get();
    if (!orderSnap.exists) {
      debugPrint("ReviewService: Order #$orderId does not exist.");
      return null;
    }

    final oData = orderSnap.data() ?? {};
    final status = (oData['status'] ?? '').toString().trim().toLowerCase();
    if (status != 'completed' && status != 'delivered') {
      debugPrint("ReviewService: Order #$orderId is not completed (status=$status).");
      return null;
    }

    if (reviewerRole == 'user') {
      final orderUserId = (oData['user_id'] ??
              oData['userId'] ??
              oData['user_uid'] ??
              oData['userUid'] ??
              '')
          .toString();
      return orderUserId == reviewerId ? oData : null;
    }
    if (reviewerRole == 'broker') {
      final orderBrokerId = (oData['broker_id'] ?? oData['brokerId'] ?? '').toString();
      return orderBrokerId == reviewerId ? oData : null;
    }
    return null;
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
      final brokerRef = _firestore.collection("Broker").doc(brokerId);
      final preChecks = await Future.wait<dynamic>([
        _fetchEligibleOrderData(
          orderId: orderId,
          reviewerId: userId,
          reviewerRole: 'user',
        ),
        brokerRef.get(),
      ]);
      final oData = preChecks[0] as Map<String, dynamic>?;
      if (oData == null) return false;

      final brokerSnap = preChecks[1] as DocumentSnapshot<Map<String, dynamic>>;
      final String reviewDocId = "review_order_${orderId}_user_${userId}_broker_$brokerId";
      final reviewRef = _firestore
          .collection("Broker")
          .doc(brokerId)
          .collection("Reviews")
          .doc(reviewDocId);
      final rootReviewRef = _firestore.collection("Reviews").doc(reviewDocId);
      final orderRef = _firestore.collection("Orders").doc(orderId);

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

      final orderUpdate = {
        'user_reviewed_broker': true,
        'broker_user_rating': rating,
        'updated_at': FieldValue.serverTimestamp(),
      };

      final batch = _firestore.batch();
      batch.set(brokerRef, {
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
      batch.set(orderRef, orderUpdate, SetOptions(merge: true));
      batch.set(
        _firestore
            .collection("User")
            .doc(userId)
            .collection("Requests")
            .doc(orderId),
        orderUpdate,
        SetOptions(merge: true),
      );
      batch.set(
        _firestore
            .collection("Broker")
            .doc(brokerId)
            .collection("IncomingRequests")
            .doc(orderId),
        orderUpdate,
        SetOptions(merge: true),
      );
      await batch.commit();

      // 4. Send real-time notification asynchronously without blocking UI
      final String notifId = "notif_brk_rev_${orderId}_$userId";
      unawaited(NotificationService().sendNotification(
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
      ));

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
      final driverRef = _firestore.collection("Driver").doc(driverId);
      final preChecks = await Future.wait<dynamic>([
        _fetchEligibleOrderData(
          orderId: orderId,
          reviewerId: reviewerId,
          reviewerRole: reviewerRole,
        ),
        driverRef.get(),
      ]);
      final oData = preChecks[0] as Map<String, dynamic>?;
      if (oData == null) return false;

      final driverSnap = preChecks[1] as DocumentSnapshot<Map<String, dynamic>>;
      final String reviewDocId = "review_order_${orderId}_${reviewerRole}_${reviewerId}_driver_$driverId";
      final reviewRef = _firestore
          .collection("Driver")
          .doc(driverId)
          .collection("Reviews")
          .doc(reviewDocId);
      final rootReviewRef = _firestore.collection("Reviews").doc(reviewDocId);

      String targetBrokerId = brokerId ?? '';
      final driverData = driverSnap.data() ?? {};
      final String driverName = (driverData['full_name'] ?? driverData['name'] ?? '').toString();
      if (targetBrokerId.isEmpty) {
        targetBrokerId = (driverData['broker_id'] ??
                driverData['brokerId'] ??
                oData['broker_id'] ??
                oData['brokerId'] ??
                '')
            .toString();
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

      final String flagKey = reviewerRole == 'broker' ? 'broker_reviewed_driver' : 'user_reviewed_driver';
      final orderUpdate = {
        flagKey: true,
        'updated_at': FieldValue.serverTimestamp(),
      };

      final batch = _firestore.batch();
      batch.set(driverRef, {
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

      if (targetBrokerId.isNotEmpty) {
        batch.set(
          _firestore
              .collection("Broker")
              .doc(targetBrokerId)
              .collection("DriverNetwork")
              .doc(driverId),
          {
            'driver_rating': avgRating,
            'rating': avgRating,
            'total_reviews': count,
            'reviews': count,
            'review_count': count,
            'updated_at': FieldValue.serverTimestamp(),
          },
          SetOptions(merge: true),
        );
      }

      batch.set(_firestore.collection("Orders").doc(orderId), orderUpdate, SetOptions(merge: true));

      if (reviewerRole == 'user') {
        batch.set(
          _firestore
              .collection("User")
              .doc(reviewerId)
              .collection("Requests")
              .doc(orderId),
          orderUpdate,
          SetOptions(merge: true),
        );
      } else if (reviewerRole == 'broker') {
        batch.set(
          _firestore
              .collection("Broker")
              .doc(reviewerId)
              .collection("IncomingRequests")
              .doc(orderId),
          orderUpdate,
          SetOptions(merge: true),
        );
      }
      await batch.commit();

      // 5. Send notification to Driver asynchronously without blocking UI
      final String notifId = "notif_drv_rev_${orderId}_$reviewerId";
      unawaited(NotificationService().sendNotification(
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
      ));

      return true;
    } catch (e) {
      debugPrint("ReviewService submitDriverReview error: $e");
      return false;
    }
  }
}
