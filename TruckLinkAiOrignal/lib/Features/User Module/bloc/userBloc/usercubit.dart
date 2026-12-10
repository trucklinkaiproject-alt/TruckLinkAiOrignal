import 'dart:async';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:trucklinkai_orignal/Core/Services/appLogger.dart';
import 'package:trucklinkai_orignal/Core/Services/notificationService.dart';
import 'package:trucklinkai_orignal/Features/User Module/bloc/userBloc/userstate.dart';

class UserCubit extends Cubit<UserState> {
  UserCubit() : super(UserInitialState());

  final FirebaseAuth _auth = FirebaseAuth.instance;
  final FirebaseFirestore firestore = FirebaseFirestore.instance;

  String userName = "";
  String userId = "";


  StreamSubscription<QuerySnapshot<Map<String, dynamic>>>? _offerListener;

  bool _isListening = false;

  /// The signed-in Shipper's name for display, or empty when no profile
  /// has been loaded for the *current* Firebase UID yet. Widgets use this to
  /// keep showing the name while the state is loading/refreshing.
  String get displayName {
    final authUid = _auth.currentUser?.uid;
    if (authUid == null || authUid != userId) return '';
    return userName;
  }

  /// Name for [state], falling back to the cached session profile.
  String nameFor(UserState state) {
    if (state is UserLoadedState && state.userName.isNotEmpty) return state.userName;
    if (state is BrokerOfferState && state.userName.isNotEmpty) return state.userName;
    return displayName;
  }

  /// Drops the cached profile (logout / account switch).
  void _resetProfile() {
    _offerListener?.cancel();
    _offerListener = null;
    _isListening = false;
    userName = "";
    userId = "";
  }

  /// Loads the logged-in user's profile once per authenticated session.
  ///
  /// * Same UID with a profile already loaded → keeps the in-memory profile
  ///   and returns without a Firestore read (no Loading flicker).
  /// * [forceRefresh] (e.g. after editing the name) → re-reads the profile
  ///   without ever emitting Loading, so the current name stays visible.
  /// * Different UID (account switch) → clears the cache and reloads.
  Future<void> fetchUserData({bool forceRefresh = false}) async {
    try {
      if (isClosed) return;

      final currentUser = _auth.currentUser;

      if (currentUser == null) {
        _resetProfile();
        if (!isClosed) {
          emit(UserErrorState("No authenticated user found."));
        }
        return;
      }

      if (userId.isNotEmpty && userId != currentUser.uid) {
        _resetProfile();
      }

      final bool hasProfile = userId == currentUser.uid && userName.isNotEmpty;
      if (hasProfile && !forceRefresh) {
        // Re-surface the cached identity if an error/loading state replaced it;
        // keep an active BrokerOfferState untouched.
        if (state is! UserLoadedState && state is! BrokerOfferState && !isClosed) {
          emit(UserLoadedState(userName, userId));
        }
        if (!_isListening) {
          _isListening = true;
          _listenBrokerOffers();
        }
        return;
      }

      if (!hasProfile) emit(UserLoadingState());

      final String uid = currentUser.uid;
      final userDoc = await firestore.collection("User").doc(uid).get();

      // The account may have changed while the read was in flight.
      if (_auth.currentUser?.uid != uid) return;

      if (!userDoc.exists) {
        if (hasProfile) return; // keep the already-loaded profile
        if (!isClosed) {
          emit(UserErrorState("User document not found."));
        }
        return;
      }

      final data = userDoc.data();
      final String loadedName = (data?["name"] ?? "").toString().trim();

      userId = uid;
      // Never replace a valid loaded name with an empty value.
      if (loadedName.isNotEmpty || userName.isEmpty) userName = loadedName;

      if (!isClosed) {
        emit(UserLoadedState(userName, userId));
      }

      if (!_isListening) {
        _isListening = true;
        _listenBrokerOffers();
      }
    } catch (e) {
      // A failed background refresh keeps the existing profile on screen.
      if (!isClosed && displayName.isEmpty) {
        emit(UserErrorState(e.toString()));
      }
    }
  }

  void _listenBrokerOffers() {
    _offerListener?.cancel();

    _offerListener = firestore
        .collection("User")
        .doc(userId)
        .collection("Requests")
        .where("status", isEqualTo: "fare_offered")
        .limit(20)
        .snapshots()
        .listen(
          (snapshot) {
            if (isClosed) return;

            if (snapshot.docs.isEmpty) {
              if (state is BrokerOfferState) {
                emit(UserLoadedState(userName, userId, pendingOffers: const []));
              }
              return;
            }

            final offers = snapshot.docs
                .map((d) => {...d.data(), "requestId": d.id, "orderId": d.id})
                .toList();

            emit(BrokerOfferState(
              userName: userName,
              uid: userId,
              offers: offers,
              requestData: offers.first,
            ));
          },
          onError: (error) {
            if (!isClosed) {
              emit(UserErrorState(error.toString()));
            }
          },
        );
  }

  /// Returns true when a request status represents an active Broker offer
  /// awaiting the Shipper/User's Accept or Reject response.
  static bool isOfferPendingStatus(String? status) {
    final norm = (status ?? '').toLowerCase().trim();
    return norm == 'fare_offered' ||
        norm == 'offer_sent' ||
        norm == 'offer_sent_by_broker' ||
        norm == 'quoted' ||
        norm == 'waiting_for_shipper';
  }

  /// Validates whether the current user can respond to [requestData].
  static String? validateOfferResponseEligibility({
    required String? authenticatedUid,
    required String ownerUid,
    required Map<String, dynamic> requestData,
  }) {
    if (authenticatedUid == null || authenticatedUid.isEmpty) {
      return "Session expired. Please log in again.";
    }
    if (ownerUid.isEmpty || ownerUid != authenticatedUid) {
      return "You are not authorized to respond to this offer.";
    }
    final status = requestData['status']?.toString();
    final decision = (requestData['shipper_decision'] ?? '').toString().toLowerCase().trim();
    if (!isOfferPendingStatus(status) || decision == 'accepted' || decision == 'rejected') {
      return "This offer has already been responded to.";
    }
    return null;
  }

  Future<void> acceptOffer(String requestId) async {
    try {
      final String? authUid = _auth.currentUser?.uid;
      final String effectiveUid = userId.isNotEmpty ? userId : (authUid ?? '');
      if (authUid == null || effectiveUid.isEmpty || effectiveUid != authUid) {
        if (!isClosed) emit(UserErrorState("Unauthorized offer response."));
        return;
      }

      final requestDoc = await firestore
          .collection("User")
          .doc(effectiveUid)
          .collection("Requests")
          .doc(requestId)
          .get();

      if (!requestDoc.exists) {
        if (!isClosed) emit(UserErrorState("Offer request not found."));
        return;
      }

      final data = requestDoc.data() ?? {};
      final docOwner = (data["userUid"] ?? data["user_uid"] ?? effectiveUid).toString();
      final validationError = validateOfferResponseEligibility(
        authenticatedUid: authUid,
        ownerUid: docOwner,
        requestData: data,
      );
      if (validationError != null) {
        if (!isClosed) emit(UserErrorState(validationError));
        return;
      }

      final String brokerId = (data["brokerId"] ?? data["broker_id"] ?? "").toString();
      final String orderNo = (data["orderNo"] ?? requestId).toString();
      final num agreedFare = data["brokerOffer"] ??
          data["quoteAmount"] ??
          data["customer_fare"] ??
          data["customerFare"] ??
          data["accepted_fare"] ??
          data["fare"] ??
          0;
      final String effectiveName = userName.isNotEmpty
          ? userName
          : (_auth.currentUser?.displayName ?? "Shipper");

      final updatePayload = {
        "status": "accepted",
        "offer_status": "Accepted by Shipper",
        "shipper_decision": "accepted",
        "shipper_name": effectiveName,
        "customer_fare": agreedFare,
        "customerFare": agreedFare,
        "accepted_fare": agreedFare,
        "accepted_at": FieldValue.serverTimestamp(),
        "updated_at": FieldValue.serverTimestamp(),
      };

      final batch = firestore.batch();

      // 1. User request
      final userReqRef = firestore
          .collection("User")
          .doc(effectiveUid)
          .collection("Requests")
          .doc(requestId);
      batch.set(userReqRef, updatePayload, SetOptions(merge: true));

      // 2. Broker incoming request
      if (brokerId.isNotEmpty) {
        final brokerReqRef = firestore
            .collection("Broker")
            .doc(brokerId)
            .collection("IncomingRequests")
            .doc(requestId);
        batch.set(brokerReqRef, updatePayload, SetOptions(merge: true));
      }

      // 3. Central root Orders document
      final orderRef = firestore.collection("Orders").doc(requestId);
      batch.set(orderRef, updatePayload, SetOptions(merge: true));

      await batch.commit();

      if (brokerId.isNotEmpty) {
        // Notify Broker of quote acceptance
        try {
          final String notifId = "quote_acc_${requestId}_$effectiveUid";
          await NotificationService().sendNotification(
            targetCollection: 'Broker',
            recipientId: brokerId,
            type: NotificationTypes.requestAccepted,
            title: 'Quote Accepted',
            body: 'Shipper $effectiveName has accepted your quote of PKR ${agreedFare.toStringAsFixed(0)} for Order #$orderNo.',
            notificationId: notifId,
            orderId: requestId,
            orderNo: orderNo,
            senderId: effectiveUid,
            senderName: effectiveName,
            receiverRole: 'Broker',
            additionalData: {
              'customer_fare': agreedFare,
            },
          );
        } catch (e, stack) {
          AppLogger.error("Failed to send quote accepted notification", e, stack, "UserCubit");
        }
      }

      if (!isClosed) {
        emit(UserLoadedState(effectiveName, effectiveUid));
      }
    } catch (e) {
      if (!isClosed) {
        emit(UserErrorState(e.toString()));
      }
    }
  }

  Future<void> rejectOffer(String requestId) async {
    try {
      final String? authUid = _auth.currentUser?.uid;
      final String effectiveUid = userId.isNotEmpty ? userId : (authUid ?? '');
      if (authUid == null || effectiveUid.isEmpty || effectiveUid != authUid) {
        if (!isClosed) emit(UserErrorState("Unauthorized offer response."));
        return;
      }

      final requestDoc = await firestore
          .collection("User")
          .doc(effectiveUid)
          .collection("Requests")
          .doc(requestId)
          .get();

      if (!requestDoc.exists) {
        if (!isClosed) emit(UserErrorState("Offer request not found."));
        return;
      }

      final data = requestDoc.data() ?? {};
      final docOwner = (data["userUid"] ?? data["user_uid"] ?? effectiveUid).toString();
      final validationError = validateOfferResponseEligibility(
        authenticatedUid: authUid,
        ownerUid: docOwner,
        requestData: data,
      );
      if (validationError != null) {
        if (!isClosed) emit(UserErrorState(validationError));
        return;
      }

      final String brokerId = (data["brokerId"] ?? data["broker_id"] ?? "").toString();
      final String orderNo = (data["orderNo"] ?? requestId).toString();
      final String effectiveName = userName.isNotEmpty
          ? userName
          : (_auth.currentUser?.displayName ?? "Shipper");

      final updatePayload = {
        "status": "rejected",
        "offer_status": "Rejected by Shipper",
        "shipper_decision": "rejected",
        "shipper_name": effectiveName,
        "rejection_actor": "shipper",
        "rejected_at": FieldValue.serverTimestamp(),
        "updated_at": FieldValue.serverTimestamp(),
      };

      final batch = firestore.batch();

      // 1. User request
      final userReqRef = firestore
          .collection("User")
          .doc(effectiveUid)
          .collection("Requests")
          .doc(requestId);
      batch.set(userReqRef, updatePayload, SetOptions(merge: true));

      // 2. Broker incoming request
      if (brokerId.isNotEmpty) {
        final brokerReqRef = firestore
            .collection("Broker")
            .doc(brokerId)
            .collection("IncomingRequests")
            .doc(requestId);
        batch.set(brokerReqRef, updatePayload, SetOptions(merge: true));
      }

      // 3. Central root Orders document
      final orderRef = firestore.collection("Orders").doc(requestId);
      batch.set(orderRef, updatePayload, SetOptions(merge: true));

      await batch.commit();

      if (brokerId.isNotEmpty) {
        // Notify Broker of quote rejection
        try {
          final String notifId = "quote_rej_${requestId}_$effectiveUid";
          await NotificationService().sendNotification(
            targetCollection: 'Broker',
            recipientId: brokerId,
            type: NotificationTypes.requestRejected,
            title: 'Quote Declined',
            body: 'Shipper $effectiveName has declined your quote for Order #$orderNo.',
            notificationId: notifId,
            orderId: requestId,
            orderNo: orderNo,
            senderId: effectiveUid,
            senderName: effectiveName,
            receiverRole: 'Broker',
          );
        } catch (e, stack) {
          AppLogger.error("Failed to send quote rejection notification", e, stack, "UserCubit");
        }
      }

      if (!isClosed) {
        emit(UserLoadedState(effectiveName, effectiveUid));
      }
    } catch (e) {
      if (!isClosed) {
        emit(UserErrorState(e.toString()));
      }
    }
  }

  /// Called on logout: stops listeners and clears the cached profile so the
  /// next account never sees the previous user's name.
  Future<void> stopListening() async {
    await _offerListener?.cancel();
    _resetProfile();
    if (!isClosed) emit(UserInitialState());
  }

  @override
  Future<void> close() async {
    await _offerListener?.cancel();

    return super.close();
  }
}
