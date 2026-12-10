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

    final authUid = FirebaseAuth.instance.currentUser?.uid;
    if (authUid == null || authUid != userId) {
      debugPrint("ReviewService: Reviewer UID mismatch or unauthenticated.");
      return false;
    }

    try {
      final String reviewDocId = "review_order_${orderId}_user_${userId}_broker_$brokerId";
      final reviewRef = _firestore
          .collection("Broker")
          .doc(brokerId)
          .collection("Reviews")
          .doc(reviewDocId);
      final rootReviewRef = _firestore.collection("Reviews").doc(reviewDocId);
      final brokerRef = _firestore.collection("Broker").doc(brokerId);
      final orderRef = _firestore.collection("Orders").doc(orderId);

      bool alreadySubmitted = false;
      bool ineligible = false;

      await _firestore.runTransaction((txn) async {
        final snaps = await Future.wait([
          txn.get(orderRef),
          txn.get(brokerRef),
          txn.get(rootReviewRef),
        ]);
        final orderSnap = snaps[0];
        final brokerSnap = snaps[1];
        final existingRoot = snaps[2];

        if (!orderSnap.exists) {
          ineligible = true;
          return;
        }
        final oData = orderSnap.data() ?? {};
        final status = (oData['status'] ?? '').toString().trim().toLowerCase();
        final orderUserId = (oData['user_id'] ??
                oData['userId'] ??
                oData['user_uid'] ??
                oData['userUid'] ??
                '')
            .toString();
        if ((status != 'completed' && status != 'delivered') ||
            orderUserId != userId) {
          ineligible = true;
          return;
        }

        if (existingRoot.exists) {
          alreadySubmitted = true;
          return;
        }

        final brokerData = brokerSnap.data() ?? {};
        final brokerName = (brokerData['companyName'] ??
                brokerData['company_name'] ??
                brokerData['name'] ??
                '')
            .toString();

        final int prevCount = (brokerData['total_reviews'] as num?)?.toInt() ??
            (brokerData['reviews'] as num?)?.toInt() ??
            (brokerData['review_count'] as num?)?.toInt() ??
            0;
        final double prevRating = (brokerData['rating'] as num?)?.toDouble() ??
            (brokerData['overall_rating'] as num?)?.toDouble() ??
            0.0;
        final double prevSum = (brokerData['rating_sum'] as num?)?.toDouble() ??
            (prevRating * prevCount);

        final int newCount = prevCount + 1;
        final double newTotalRating = prevSum + rating;
        final double avgRating =
            double.parse((newTotalRating / newCount).toStringAsFixed(1));

        final int bucket = rating.round().clamp(1, 5);
        final Map<String, int> stars = {
          'star_1': (brokerData['star_1'] as num?)?.toInt() ?? 0,
          'star_2': (brokerData['star_2'] as num?)?.toInt() ?? 0,
          'star_3': (brokerData['star_3'] as num?)?.toInt() ?? 0,
          'star_4': (brokerData['star_4'] as num?)?.toInt() ?? 0,
          'star_5': (brokerData['star_5'] as num?)?.toInt() ?? 0,
        };
        stars['star_$bucket'] = (stars['star_$bucket'] ?? 0) + 1;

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

        txn.set(reviewRef, reviewData);
        txn.set(rootReviewRef, reviewData);
        txn.set(brokerRef, {
          'rating': avgRating,
          'overall_rating': avgRating,
          'broker_rating': avgRating,
          'rating_sum': newTotalRating,
          'total_reviews': newCount,
          'reviews': newCount,
          'review_count': newCount,
          'last_review_id': reviewDocId,
          ...stars,
          'updated_at': FieldValue.serverTimestamp(),
        }, SetOptions(merge: true));
        txn.set(orderRef, {
          'user_reviewed_broker': true,
          'broker_user_rating': rating,
          'updated_at': FieldValue.serverTimestamp(),
        }, SetOptions(merge: true));
      });

      if (ineligible || alreadySubmitted) {
        return false;
      }

      // Non-blocking secondary mirror flags & notification
      final orderUpdate = {
        'user_reviewed_broker': true,
        'broker_user_rating': rating,
        'updated_at': FieldValue.serverTimestamp(),
      };
      unawaited(Future.wait([
        _firestore
            .collection("User")
            .doc(userId)
            .collection("Requests")
            .doc(orderId)
            .set(orderUpdate, SetOptions(merge: true))
            .catchError((_) {}),
        _firestore
            .collection("Broker")
            .doc(brokerId)
            .collection("IncomingRequests")
            .doc(orderId)
            .set(orderUpdate, SetOptions(merge: true))
            .catchError((_) {}),
        NotificationService().sendNotification(
          targetCollection: 'Broker',
          recipientId: brokerId,
          type: NotificationTypes.newReview,
          title: 'New Broker Review',
          body: '$userName rated you $rating stars: "${comment.isNotEmpty ? comment : 'No comment'}"',
          notificationId: "notif_brk_rev_${orderId}_$userId",
          orderId: orderId,
          senderId: userId,
          senderName: userName,
          receiverRole: 'Broker',
          additionalData: {
            'rating': rating,
            'comment': comment,
          },
        ),
      ]));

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

    final authUid = FirebaseAuth.instance.currentUser?.uid;
    if (authUid == null || authUid != reviewerId) {
      debugPrint("ReviewService: Reviewer UID mismatch or unauthenticated.");
      return false;
    }

    try {
      final String reviewDocId =
          "review_order_${orderId}_${reviewerRole}_${reviewerId}_driver_$driverId";
      final reviewRef = _firestore
          .collection("Driver")
          .doc(driverId)
          .collection("Reviews")
          .doc(reviewDocId);
      final rootReviewRef = _firestore.collection("Reviews").doc(reviewDocId);
      final driverRef = _firestore.collection("Driver").doc(driverId);
      final orderRef = _firestore.collection("Orders").doc(orderId);

      String targetBrokerId = brokerId ?? '';
      double avgRating = rating;
      int newCount = 1;
      bool alreadySubmitted = false;
      bool ineligible = false;

      await _firestore.runTransaction((txn) async {
        final snaps = await Future.wait([
          txn.get(orderRef),
          txn.get(driverRef),
          txn.get(rootReviewRef),
        ]);
        final orderSnap = snaps[0];
        final driverSnap = snaps[1];
        final existingRoot = snaps[2];

        if (!orderSnap.exists) {
          ineligible = true;
          return;
        }
        final oData = orderSnap.data() ?? {};
        final status = (oData['status'] ?? '').toString().trim().toLowerCase();
        if (status != 'completed' && status != 'delivered') {
          ineligible = true;
          return;
        }
        if (reviewerRole == 'user') {
          final orderUserId = (oData['user_id'] ??
                  oData['userId'] ??
                  oData['user_uid'] ??
                  oData['userUid'] ??
                  '')
              .toString();
          if (orderUserId != reviewerId) {
            ineligible = true;
            return;
          }
        } else if (reviewerRole == 'broker') {
          final orderBrokerId =
              (oData['broker_id'] ?? oData['brokerId'] ?? '').toString();
          if (orderBrokerId != reviewerId) {
            ineligible = true;
            return;
          }
        } else {
          ineligible = true;
          return;
        }

        if (existingRoot.exists) {
          alreadySubmitted = true;
          return;
        }

        final driverData = driverSnap.data() ?? {};
        final String driverName =
            (driverData['full_name'] ?? driverData['name'] ?? '').toString();
        if (targetBrokerId.isEmpty) {
          targetBrokerId = (driverData['broker_id'] ??
                  driverData['brokerId'] ??
                  oData['broker_id'] ??
                  oData['brokerId'] ??
                  '')
              .toString();
        }

        final int prevCount = (driverData['total_reviews'] as num?)?.toInt() ??
            (driverData['reviews'] as num?)?.toInt() ??
            (driverData['review_count'] as num?)?.toInt() ??
            0;
        final double prevRating =
            (driverData['driver_rating'] as num?)?.toDouble() ??
                (driverData['rating'] as num?)?.toDouble() ??
                (driverData['overall_rating'] as num?)?.toDouble() ??
                0.0;
        final double prevSum = (driverData['rating_sum'] as num?)?.toDouble() ??
            (prevRating * prevCount);

        newCount = prevCount + 1;
        final double newTotalRating = prevSum + rating;
        avgRating =
            double.parse((newTotalRating / newCount).toStringAsFixed(1));

        final int bucket = rating.round().clamp(1, 5);
        final Map<String, int> stars = {
          'star_1': (driverData['star_1'] as num?)?.toInt() ?? 0,
          'star_2': (driverData['star_2'] as num?)?.toInt() ?? 0,
          'star_3': (driverData['star_3'] as num?)?.toInt() ?? 0,
          'star_4': (driverData['star_4'] as num?)?.toInt() ?? 0,
          'star_5': (driverData['star_5'] as num?)?.toInt() ?? 0,
        };
        stars['star_$bucket'] = (stars['star_$bucket'] ?? 0) + 1;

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

        final String flagKey = reviewerRole == 'broker'
            ? 'broker_reviewed_driver'
            : 'user_reviewed_driver';

        txn.set(reviewRef, reviewData);
        txn.set(rootReviewRef, reviewData);
        txn.set(driverRef, {
          'driver_rating': avgRating,
          'rating': avgRating,
          'overall_rating': avgRating,
          'rating_sum': newTotalRating,
          'total_reviews': newCount,
          'reviews': newCount,
          'review_count': newCount,
          'last_review_id': reviewDocId,
          ...stars,
          'updated_at': FieldValue.serverTimestamp(),
        }, SetOptions(merge: true));
        txn.set(orderRef, {
          flagKey: true,
          'updated_at': FieldValue.serverTimestamp(),
        }, SetOptions(merge: true));
      });

      if (ineligible || alreadySubmitted) {
        return false;
      }

      // Non-blocking secondary mirrors & notification
      final String flagKey = reviewerRole == 'broker'
          ? 'broker_reviewed_driver'
          : 'user_reviewed_driver';
      final orderUpdate = {
        flagKey: true,
        'updated_at': FieldValue.serverTimestamp(),
      };
      final List<Future<void>> asyncUpdates = [
        NotificationService().sendNotification(
          targetCollection: 'Driver',
          recipientId: driverId,
          type: NotificationTypes.newReview,
          title: 'New Rating Received',
          body: '$reviewerName rated your trip $rating stars: "${comment.isNotEmpty ? comment : 'Good trip'}"',
          notificationId: "notif_drv_rev_${orderId}_$reviewerId",
          orderId: orderId,
          senderId: reviewerId,
          senderName: reviewerName,
          receiverRole: 'Driver',
          additionalData: {
            'rating': rating,
            'comment': comment,
            'reviewer_role': reviewerRole,
          },
        ),
      ];
      if (targetBrokerId.isNotEmpty) {
        asyncUpdates.add(_firestore
            .collection("Broker")
            .doc(targetBrokerId)
            .collection("DriverNetwork")
            .doc(driverId)
            .set({
              'driver_rating': avgRating,
              'rating': avgRating,
              'total_reviews': newCount,
              'reviews': newCount,
              'review_count': newCount,
              'updated_at': FieldValue.serverTimestamp(),
            }, SetOptions(merge: true))
            .catchError((_) {}));
      }
      if (reviewerRole == 'user') {
        asyncUpdates.add(_firestore
            .collection("User")
            .doc(reviewerId)
            .collection("Requests")
            .doc(orderId)
            .set(orderUpdate, SetOptions(merge: true))
            .catchError((_) {}));
      } else {
        asyncUpdates.add(_firestore
            .collection("Broker")
            .doc(reviewerId)
            .collection("IncomingRequests")
            .doc(orderId)
            .set(orderUpdate, SetOptions(merge: true))
            .catchError((_) {}));
      }
      unawaited(Future.wait(asyncUpdates));

      return true;
    } catch (e) {
      debugPrint("ReviewService submitDriverReview error: $e");
      return false;
    }
  }
}
