import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:trucklinkai_orignal/Core/Services/appLogger.dart';
import 'package:trucklinkai_orignal/Core/Services/notificationService.dart';
import 'package:trucklinkai_orignal/Features/Broker%20Module/bloc/brokerAssignDriverBloc/brokerAssignDriverState.dart';
import 'package:trucklinkai_orignal/Features/Broker%20Module/bloc/brokerDriverNetworkBloc/brokerDriverNetworkCubit.dart';

class BrokerAssignDriverCubit extends Cubit<BrokerAssignDriverState> {
  BrokerAssignDriverCubit() : super(BrokerAssignDriverInitialState());

  final FirebaseFirestore _firestore = FirebaseFirestore.instance;

  /// Fetches genuine, active, available drivers from the current Broker's network
  /// whose vehicle_type matches the Order's required vehicle type.
  Future<void> fetchEligibleDrivers({
    required String brokerId,
    required String requiredVehicleType,
  }) async {
    try {
      if (isClosed) return;
      emit(BrokerAssignDriverLoadingState());

      final [networkSnap, driversSnap] = await Future.wait([
        _firestore
            .collection("Broker")
            .doc(brokerId)
            .collection("DriverNetwork")
            .get(),
        _firestore
            .collection("Driver")
            .where("broker_id", isEqualTo: brokerId)
            .get(),
      ]);

      final Map<String, Map<String, dynamic>> mergedDrivers = {};
      for (final doc in networkSnap.docs) {
        mergedDrivers[doc.id] = {'id': doc.id, 'driver_id': doc.id, ...doc.data()};
      }
      for (final doc in driversSnap.docs) {
        final existing = mergedDrivers[doc.id] ?? {'id': doc.id, 'driver_id': doc.id};
        mergedDrivers[doc.id] = {...existing, ...doc.data(), 'id': doc.id};
      }

      final targetVehicleType = requiredVehicleType.trim().toLowerCase();

      final List<Map<String, dynamic>> eligible = [];
      for (final data in mergedDrivers.values) {
        final presence = BrokerDriverNetworkCubit.evaluatePresence(data);
        if (!presence.isAvailableForAssignment) {
          continue;
        }

        final driverVehicleType =
            (data['vehicle_type'] ?? data['vehicleType'] ?? '').toString().trim().toLowerCase();

        if (targetVehicleType.isEmpty ||
            targetVehicleType == 'any' ||
            driverVehicleType == targetVehicleType ||
            driverVehicleType.contains(targetVehicleType) ||
            targetVehicleType.contains(driverVehicleType)) {
          eligible.add(data);
        }
      }

      if (!isClosed) {
        emit(BrokerAssignDriverLoadedState(
          eligibleDrivers: eligible,
          requiredVehicleType: requiredVehicleType,
        ));
      }
    } catch (e) {
      if (!isClosed) {
        emit(BrokerAssignDriverErrorState("Failed to fetch eligible drivers: ${e.toString()}"));
      }
    }
  }

  /// Sends a Broker -> Driver Offer Request for an Order.
  /// Enforces duplicate active offer protection and updates Order status.
  Future<void> sendDriverOffer({
    required String brokerId,
    required Map<String, dynamic> orderData,
    required Map<String, dynamic> driverData,
    required double fareAmount,
  }) async {
    try {
      final String orderId = (orderData['orderId'] ?? orderData['id'] ?? orderData['orderNo'] ?? '').toString();
      final String orderNo = (orderData['orderNo'] ?? orderId).toString();
      final String userUid = (orderData['userUid'] ?? orderData['user_uid'] ?? '').toString();
      final String driverId = (driverData['driver_id'] ?? driverData['driverId'] ?? driverData['id'] ?? '').toString();
      final String driverName = (driverData['name'] ?? driverData['driver_name'] ?? 'Driver').toString();
      final String vehicleType = (driverData['vehicle_type'] ?? orderData['vehicleType'] ?? 'Truck').toString();
      final String vehicleNumber = (driverData['vehicle_number'] ?? 'Not specified').toString();

      if (orderId.isEmpty) {
        emit(BrokerAssignDriverErrorState("Invalid Order ID."));
        return;
      }
      if (driverId.isEmpty) {
        emit(BrokerAssignDriverErrorState("Invalid Driver ID."));
        return;
      }
      if (fareAmount <= 0) {
        emit(BrokerAssignDriverErrorState("Please enter a valid fare amount."));
        return;
      }

      emit(BrokerAssignDriverSendingState(driverId));

      // Phase 2.6: Prevent multiple active driver offers for the same order across ALL drivers.
      final anyActiveOffers = await _firestore
          .collection("Orders")
          .doc(orderId)
          .collection("DriverOffers")
          .where("status", whereIn: ["pending", "accepted_by_driver"])
          .get();

      if (anyActiveOffers.docs.isNotEmpty) {
        final activeDoc = anyActiveOffers.docs.first.data();
        final activeDriverName = activeDoc['driver_name'] ?? 'another driver';
        final activeStatus = activeDoc['status'];
        emit(BrokerAssignDriverErrorState(
          "An active offer ($activeStatus) already exists for $activeDriverName on Order #$orderNo. Wait for them to respond or cancel it first.",
        ));
        return;
      }

      // Atomically claim the order for this driver before any offer is written.
      // Reading and writing Orders/{orderId} in one transaction serialises
      // against a Shipper cancellation (ShipperOrderCancellationService), so a
      // cancelled order can never be assigned and a cancellation can never
      // overwrite an assignment.
      final orderRef = _firestore.collection("Orders").doc(orderId);
      Map<String, dynamic>? preClaim;
      final String? blockedReason = await _firestore.runTransaction<String?>((txn) async {
        final snap = await txn.get(orderRef);
        final data = snap.data() ?? {};
        final orderStatus = (data['status'] ?? '').toString().toLowerCase().trim();
        if (orderStatus == 'cancelled' || orderStatus == 'canceled') {
          return (data['cancelled_by'] ?? '').toString() == 'shipper'
              ? "Order #$orderNo was cancelled by the shipper and can no longer be assigned."
              : "Order #$orderNo was cancelled and can no longer be assigned.";
        }
        if (orderStatus == 'rejected') {
          return "Order #$orderNo was rejected and can no longer be assigned.";
        }
        if (orderStatus == 'accepted_by_driver' ||
            orderStatus == 'in_transit' ||
            orderStatus == 'completed') {
          return "Order #$orderNo has already been assigned or completed ($orderStatus).";
        }
        preClaim = {
          'status': data['status'],
          'assigned_driver_id': data['assigned_driver_id'],
        };
        txn.set(orderRef, {
          'status': 'driver_offer_sent',
          'assigned_driver_id': driverId,
          'updated_at': FieldValue.serverTimestamp(),
        }, SetOptions(merge: true));
        return null;
      });
      if (blockedReason != null) {
        emit(BrokerAssignDriverErrorState(blockedReason));
        return;
      }

      try {
        await _writeDriverOffer(
          brokerId: brokerId,
          orderData: orderData,
          driverData: driverData,
          fareAmount: fareAmount,
          orderId: orderId,
          orderNo: orderNo,
          userUid: userUid,
          driverId: driverId,
          driverName: driverName,
          vehicleType: vehicleType,
          vehicleNumber: vehicleNumber,
        );
      } catch (e) {
        // Release the claim so the order is not left assigned without an offer.
        try {
          await orderRef.set({
            'status': preClaim?['status'],
            'assigned_driver_id': preClaim?['assigned_driver_id'],
            'updated_at': FieldValue.serverTimestamp(),
          }, SetOptions(merge: true));
        } catch (_) {}
        rethrow;
      }
    } catch (e) {
      if (!isClosed) {
        emit(BrokerAssignDriverErrorState("Failed to send driver offer: ${e.toString()}"));
      }
    }
  }

  /// Writes the driver offer, mirrors and notifications (unchanged flow) once
  /// the order has been claimed.
  Future<void> _writeDriverOffer({
    required String brokerId,
    required Map<String, dynamic> orderData,
    required Map<String, dynamic> driverData,
    required double fareAmount,
    required String orderId,
    required String orderNo,
    required String userUid,
    required String driverId,
    required String driverName,
    required String vehicleType,
    required String vehicleNumber,
  }) async {
    {
      final String offerId = DateTime.now().millisecondsSinceEpoch.toString();

      final offerPayload = {
        'offer_id': offerId,
        'order_id': orderId,
        'order_no': orderNo,
        'broker_id': brokerId,
        'broker_name': orderData['brokerName'] ?? 'Broker',
        'driver_id': driverId,
        'driver_name': driverName,
        'driver_phone': driverData['phone'] ?? driverData['driver_phone'] ?? '',
        'vehicle_type': vehicleType,
        'vehicle_number': vehicleNumber,
        'fare': fareAmount,
        'status': 'pending',
        'created_at': FieldValue.serverTimestamp(),
        // Complete Order Details Snapshot (PART 19)
        'user_uid': userUid,
        'pickup_city': orderData['pickupCity'] ?? orderData['pickup_city'] ?? '',
        'drop_city': orderData['dropCity'] ?? orderData['drop_city'] ?? '',
        'pickup_comp': orderData['pickupComp'] ?? orderData['pickup_comp'] ?? '',
        'drop_comp': orderData['dropComp'] ?? orderData['drop_comp'] ?? '',
        'pickup_lat': (orderData['pickup_lat'] ?? orderData['pickupLatitude'] ?? orderData['pickupLat'] as num?)?.toDouble() ?? 0.0,
        'pickup_lng': (orderData['pickup_lng'] ?? orderData['pickupLongitude'] ?? orderData['pickupLng'] as num?)?.toDouble() ?? 0.0,
        'drop_lat': (orderData['drop_lat'] ?? orderData['dropLatitude'] ?? orderData['dropLat'] as num?)?.toDouble() ?? 0.0,
        'drop_lng': (orderData['drop_lng'] ?? orderData['dropLongitude'] ?? orderData['dropLng'] as num?)?.toDouble() ?? 0.0,
        'item_type': orderData['itemType'] ?? orderData['item_type'] ?? '',
        'weight': orderData['weight'] ?? 0,
        'quantity': orderData['quantity'] ?? 0,
        'additional_info': orderData['additionalInfo'] ?? orderData['additional_info'] ?? '',
        'date': orderData['date'] ?? '',
      };


      // Write Offer under Orders/{orderId}/DriverOffers/{offerId}
      await _firestore
          .collection("Orders")
          .doc(orderId)
          .collection("DriverOffers")
          .doc(offerId)
          .set(offerPayload);

      // Write mirrored record under Driver/{driverId}/ReceivedOffers/{offerId} for fast indexing
      await _firestore
          .collection("Driver")
          .doc(driverId)
          .collection("ReceivedOffers")
          .doc(offerId)
          .set(offerPayload);

      // Notify Driver of assignment
      try {
        final String driverNotifId = "driver_offer_${orderId}_$offerId";
        await NotificationService().sendNotification(
          targetCollection: 'Driver',
          recipientId: driverId,
          type: NotificationTypes.driverAssigned,
          title: 'New Shipment Assignment',
          body: 'You have a new shipment assignment for Order #$orderNo. Driver Fare: PKR ${fareAmount.toStringAsFixed(0)}',
          notificationId: driverNotifId,
          orderId: orderId,
          orderNo: orderNo,
          senderId: brokerId,
          receiverRole: 'Driver',
          additionalData: {
            'driver_fare': fareAmount,
            'offer_id': offerId,
          },
        );
      } catch (e, stack) {
        AppLogger.error("Failed to send driver assignment offer notification", e, stack, "BrokerAssignDriverCubit");
      }

      final String driverPhone = (driverData['phone'] ?? driverData['driver_phone'] ?? '').toString();

      // Update Order Status in Orders, Broker/IncomingRequests, and User/Requests
      // Strictly preserve customer_fare / accepted_fare — store driver payment separately.
      final updateData = {
        'status': 'driver_offer_sent',
        'assignment_status': 'Waiting for Driver Acceptance',
        'assigned_driver_id': driverId,
        'assigned_driver_name': driverName,
        'assigned_driver_phone': driverPhone,
        'assigned_fare': fareAmount,
        'driver_fare': fareAmount,
        'driverFare': fareAmount,
        'broker_driver_fare': fareAmount,
        'driver_offer_sent_at': FieldValue.serverTimestamp(),
        'updated_at': FieldValue.serverTimestamp(),
      };

      await _firestore.collection("Orders").doc(orderId).set(updateData, SetOptions(merge: true));

      await _firestore
          .collection("Broker")
          .doc(brokerId)
          .collection("IncomingRequests")
          .doc(orderId)
          .set(updateData, SetOptions(merge: true));

      // Broker Notification for driver offer sent (official assignment occurs after driver accepts)
      try {
        final String brokerNotifId = "driver_offer_sent_${orderId}_$driverId";
        await NotificationService().sendNotification(
          targetCollection: 'Broker',
          recipientId: brokerId,
          type: NotificationTypes.driverAssigned,
          title: 'Driver Offer Sent',
          body: 'Offer of PKR ${fareAmount.toStringAsFixed(0)} sent to $driverName for Order #$orderNo. Waiting for Driver Acceptance.',
          notificationId: brokerNotifId,
          orderId: orderId,
          orderNo: orderNo,
          senderId: brokerId,
          additionalData: {
            'driver_id': driverId,
            'driver_name': driverName,
            'driver_fare': fareAmount,
          },
        );
      } catch (e, stack) {
        AppLogger.error("Failed to send broker driver offer notification", e, stack, "BrokerAssignDriverCubit");
      }

      if (userUid.isNotEmpty) {
        try {
          await _firestore
              .collection("User")
              .doc(userUid)
              .collection("Requests")
              .doc(orderId)
              .set(updateData, SetOptions(merge: true));
        } catch (e, stack) {
          AppLogger.error("Failed to update User Request with driver offer status", e, stack, "BrokerAssignDriverCubit");
        }
      }

      if (!isClosed) {
        emit(BrokerAssignDriverSuccessState(
          "Offer of PKR ${fareAmount.toStringAsFixed(0)} successfully sent to $driverName!",
        ));
      }
    }
  }
}
