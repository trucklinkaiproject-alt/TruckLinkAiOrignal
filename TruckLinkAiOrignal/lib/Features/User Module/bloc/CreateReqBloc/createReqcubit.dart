import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:intl/intl.dart';
import 'package:trucklinkai_orignal/Core/Services/appLogger.dart';
import 'package:trucklinkai_orignal/Core/Services/notificationService.dart';
import 'package:trucklinkai_orignal/Core/Services/pendingOrderSyncService.dart';
import 'package:trucklinkai_orignal/Features/User%20Module/Models/userRequestDataModel.dart';
import 'package:trucklinkai_orignal/Features/User%20Module/bloc/CreateReqBloc/createReqstate.dart';

class CreateReqCubit extends Cubit<CreateReqState> {
  CreateReqCubit() : super(CreateReqInitialState());

  final FirebaseFirestore _firestore = FirebaseFirestore.instance;
  UserRequestDataModel? currentRequest;
  String orderStatus = "pending";
  String orderNo='notKnown';

  Future<void> createInitialRequest(
    String userUid,
    String pickupCity,
    String dropCity,
    String pickupComp,
    String dropComp,
    String itemType,
    String vehicleType,
    String additionalInfo,
    int weight,
    int quantity, {
    double pickupLat = 0.0,
    double pickupLng = 0.0,
    double dropLat = 0.0,
    double dropLng = 0.0,
  }) async {
    try {
      emit(CreateReqLoadingState());

      final String? authUid = FirebaseAuth.instance.currentUser?.uid;
      if (authUid == null || authUid.isEmpty) {
        emit(CreateReqErrorState("Session expired. Please log in again before creating a shipment request."));
        return;
      }

      final String effectiveUserUid = authUid;
      if (weight <= 0 || quantity <= 0) {
        emit(CreateReqErrorState("Weight and quantity must both be greater than 0."));
        return;
      }

      // Collision-free order ID (Firestore auto-ID). A timestamp ID could
      // collide when two shippers submit in the same millisecond.
      final String orderId = _firestore.collection('Orders').doc().id;

      // Atomically reserve the next order number inside a transaction.
      // This prevents race conditions when multiple users create orders simultaneously.
      String allocatedOrderNo;
      try {
        allocatedOrderNo = await _firestore.runTransaction<String>((txn) async {
          final appVarsRef = _firestore.collection("AppData").doc("appVariables");
          final snap = await txn.get(appVarsRef);

          int current = 1;
          if (snap.exists) {
            final raw = snap.data()?['orderNo'];
            if (raw is int) {
              current = raw;
            } else if (raw is String) {
              current = int.tryParse(raw) ?? 1;
            }
          }

          // Increment counter atomically
          txn.set(appVarsRef, {'orderNo': current + 1}, SetOptions(merge: true));
          return current.toString();
        });
      } catch (txnError) {
        // Never invent a random order number: it could duplicate a real one.
        AppLogger.warn("Order counter transaction failed: $txnError", "CreateReqCubit");
        if (!isRetryableWriteError(txnError)) {
          emit(CreateReqErrorState("Could not reserve an order number. Please check your connection and try again."));
          return;
        }
        // Firebase quota exhausted / unreachable: the real number is reserved
        // when the request is finally synced (PendingOrderSyncService).
        allocatedOrderNo = '';
      }

      currentRequest = UserRequestDataModel(
        userUid: effectiveUserUid,
        pickupCity: pickupCity,
        dropCity: dropCity,
        pickupComp: pickupComp,
        dropComp: dropComp,
        itemType: itemType,
        vehicleType: vehicleType,
        additionalInfo: additionalInfo,
        weight: weight,
        quantity: quantity,
        orderId: orderId,
        orderNo: allocatedOrderNo,
        pickupLat: pickupLat,
        pickupLng: pickupLng,
        dropLat: dropLat,
        dropLng: dropLng,
        status: orderStatus,
        date: DateFormat('dd-MM-yyyy, hh:mm a').format(DateTime.now()),
      );

      emit(CreateReqSuccessState("Request created successfully!"));
    } catch (e) {
      emit(CreateReqErrorState("Failed to create request: ${e.toString()}"));
    }
  }

  Future<void> createRequestToBroker(String brokerId) async {
    try {
      emit(CreateReqLoadingState());
      if (currentRequest == null) {
        emit(CreateReqErrorState("No shipment order details available."));
        return;
      }

      final String? authUid = FirebaseAuth.instance.currentUser?.uid;
      if (authUid == null || authUid.isEmpty) {
        emit(CreateReqErrorState("Session expired. Please log in again before sending a request."));
        return;
      }

      final String normalizedBrokerId = brokerId.trim();
      if (normalizedBrokerId.isEmpty) {
        emit(CreateReqErrorState("Please select a valid verified broker."));
        return;
      }

      currentRequest!.userUid = authUid;
      currentRequest!.brokerId = normalizedBrokerId;
      currentRequest!.status = 'pending';
      final orderId = currentRequest!.orderId;
      final userUid = currentRequest!.userUid;
      final writer = OrderWriteService(_firestore);

      // Atomically create the order across all mirrored locations
      // (User/{uid}/Requests, Broker/{b}/IncomingRequests, root Orders) plus
      // the broker request counter. If Firebase is out of quota or
      // unreachable, the complete request is kept on this device and synced
      // later; it is NOT reported as submitted.
      try {
        if (currentRequest!.orderNo.trim().isEmpty) {
          currentRequest!.orderNo = await writer.allocateOrderNumber();
        }
        await writer.commitNewOrder(
          orderId: orderId,
          userUid: userUid,
          brokerId: normalizedBrokerId,
          data: jsonSafeOrderData(currentRequest!.toMap()),
        );
      } catch (writeError) {
        if (!isRetryableWriteError(writeError)) rethrow;
        AppLogger.warn("Order write deferred (pending sync): $writeError", "CreateReqCubit");
        final now = DateTime.now();
        final op = PendingOrderOperation(
          orderId: orderId,
          userUid: userUid,
          brokerId: normalizedBrokerId,
          data: jsonSafeOrderData(currentRequest!.toMap()),
          createdAt: now,
          attempts: 1,
          lastError: writeError is FirebaseException ? writeError.code : writeError.runtimeType.toString(),
        );
        op.nextAttemptAt = now.add(PendingOrderSyncService.instance.backoffFor(1));
        await PendingOrderSyncService.instance.enqueue(op);
        currentRequest = null;
        emit(CreateReqPendingSyncState(
          "Saved on this device, not sent yet. The server is busy (daily limit reached or offline). "
          "Your request will be sent automatically and will appear as 'Pending Sync' until then.",
        ));
        return;
      }

      // Notify Broker of new shipment request
      try {
        final String notifId = "req_new_${orderId}_$userUid";
        await NotificationService().sendNotification(
          targetCollection: 'Broker',
          recipientId: normalizedBrokerId,
          type: NotificationTypes.newRequest,
          title: 'New Shipment Request',
          body: 'New request for Order #${currentRequest!.orderNo}: ${currentRequest!.pickupCity} → ${currentRequest!.dropCity} (${currentRequest!.vehicleType})',
          notificationId: notifId,
          orderId: orderId,
          orderNo: currentRequest!.orderNo,
          senderId: userUid,
          receiverRole: 'Broker',
        );
      } catch (e, stack) {
        AppLogger.error("Failed to send new shipment notification", e, stack, "CreateReqCubit");
      }

      // The request has been sent; clear it so it can never be re-submitted
      // (which would overwrite the order) by returning to this screen.
      currentRequest = null;

      emit(CreateReqSuccessState("Shipment request submitted successfully!"));
    } on FirebaseException catch (e, stack) {
      AppLogger.error("CreateReqCubit Firebase error (${e.code})", e, stack, "CreateReqCubit");
      if (e.code == 'permission-denied') {
        emit(CreateReqErrorState("Permission denied while submitting request. Please check your login session and shipment fields."));
      } else {
        emit(CreateReqErrorState("Unable to submit request: ${e.message ?? e.code}"));
      }
    } catch (e, stack) {
      AppLogger.error("CreateReqCubit unexpected error", e, stack, "CreateReqCubit");
      emit(CreateReqErrorState("Failed to create request: ${e.toString()}"));
    }
  }
}
