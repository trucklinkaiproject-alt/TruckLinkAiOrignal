import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:trucklinkai_orignal/Core/Services/appLogger.dart';
import 'package:trucklinkai_orignal/Core/Services/notificationService.dart';
import 'package:trucklinkai_orignal/Features/Driver%20Module/Models/driverModel.dart';
import 'package:trucklinkai_orignal/Features/Driver%20Module/bloc/findBrokerBloc/findBrokerState.dart';

class FindBrokerCubit extends Cubit<FindBrokerState> {
  FindBrokerCubit() : super(FindBrokerInitialState());

  final FirebaseFirestore _firestore = FirebaseFirestore.instance;

  List<Map<String, dynamic>> _allBrokers = [];
  Set<String> _requestedBrokerIds = {};
  String _currentQuery = '';
  bool _isFetching = false;

  /// Fetches eligible brokers from "Broker" collection and resolves pending join requests
  /// with strict timeouts and bounded error handling so the UI never hangs on a loading skeleton.
  Future<void> fetchBrokers({required String driverId}) async {
    if (_isFetching) return;
    _isFetching = true;
    try {
      if (isClosed) return;
      emit(FindBrokerLoadingState());

      final String effectiveDriverId = driverId.trim().isNotEmpty
          ? driverId.trim()
          : (FirebaseAuth.instance.currentUser?.uid ?? '');

      if (effectiveDriverId.isEmpty) {
        emit(FindBrokerErrorState("Unable to identify your driver session. Please try again."));
        return;
      }

      // 1. Fetch brokers from the existing "Broker" collection with timeout
      final QuerySnapshot snapshot = await _firestore
          .collection("Broker")
          .get()
          .timeout(const Duration(seconds: 15));

      final Set<String> seenIds = {};
      final List<Map<String, dynamic>> eligibleBrokers = [];

      for (final doc in snapshot.docs) {
        if (seenIds.contains(doc.id)) continue;
        final data = doc.data() as Map<String, dynamic>? ?? {};

        // Exclude current driver from appearing as a broker
        if (doc.id == effectiveDriverId || data['uid']?.toString() == effectiveDriverId) {
          continue;
        }

        // Preserve existing eligibility: exclude blocked/suspended/unverified accounts
        final status = (data['status'] ?? '').toString().trim().toLowerCase();
        if (status == 'blocked' || status == 'suspended') continue;
        if (data['email_verified'] == false &&
            (status == 'unverified' || status == 'waiting_for_email_verification')) {
          continue;
        }

        seenIds.add(doc.id);
        eligibleBrokers.add({
          "id": doc.id,
          ...data,
        });
      }

      _allBrokers = eligibleBrokers;
      _requestedBrokerIds = {};

      // 2. Resolve pending join requests safely without blocking forever
      try {
        final driverDoc = await _firestore
            .collection('Driver')
            .doc(effectiveDriverId)
            .get()
            .timeout(const Duration(seconds: 6));
        final dData = driverDoc.data();
        if (dData != null) {
          final reqStatus = (dData['request_status'] ?? '').toString().trim().toLowerCase();
          final activeBrokerId = (dData['active_request_broker_id'] ?? '').toString().trim();
          if ((reqStatus == 'pending' || reqStatus == 'requested') && activeBrokerId.isNotEmpty) {
            _requestedBrokerIds.add(activeBrokerId);
          }
        }
      } catch (e) {
        AppLogger.warn("FindBrokerCubit driver doc check warning: $e", "FindBrokerCubit");
      }

      try {
        final requestsSnap = await _firestore
            .collectionGroup('DriverRequests')
            .where('driver_id', isEqualTo: effectiveDriverId)
            .get()
            .timeout(const Duration(seconds: 6));

        for (final doc in requestsSnap.docs) {
          final data = doc.data();
          final status = (data['status'] ?? '').toString().trim().toLowerCase();
          if (status == 'pending' || status == 'requested') {
            final bId = (data['broker_id'] ?? data['brokerId'] ?? doc.reference.parent.parent?.id)?.toString();
            if (bId != null && bId.isNotEmpty) {
              _requestedBrokerIds.add(bId);
            }
          }
        }
      } catch (err) {
        AppLogger.warn("FindBrokerCubit collectionGroup failed, using bounded parallel fallback: $err", "FindBrokerCubit");
        try {
          await Future.wait(
            _allBrokers.map((broker) async {
              final String brokerId = broker["id"] as String;
              try {
                final requestDoc = await _firestore
                    .collection("Broker")
                    .doc(brokerId)
                    .collection("DriverRequests")
                    .doc(effectiveDriverId)
                    .get()
                    .timeout(const Duration(seconds: 5));

                if (requestDoc.exists) {
                  final data = requestDoc.data();
                  final st = (data?['status'] ?? '').toString().trim().toLowerCase();
                  if (st == 'pending' || st == 'requested') {
                    _requestedBrokerIds.add(brokerId);
                  }
                }
              } catch (_) {}
            }),
          ).timeout(const Duration(seconds: 8));
        } catch (_) {}
      }

      _applyFilter();
    } on FirebaseException catch (e, stack) {
      AppLogger.error("Firestore error loading brokers", e, stack, "FindBrokerCubit");
      if (!isClosed) {
        final msg = e.code == 'permission-denied'
            ? "Permission denied while loading brokers. Please verify your account and try again."
            : (e.message ?? "Failed to load brokers.");
        emit(FindBrokerErrorState(msg));
      }
    } catch (e, stack) {
      AppLogger.error("Failed to load brokers", e, stack, "FindBrokerCubit");
      if (!isClosed) {
        emit(FindBrokerErrorState("Unable to load brokers right now. Please check your connection and retry."));
      }
    } finally {
      _isFetching = false;
    }
  }

  /// Filters brokers by name
  void searchBrokers(String query) {
    _currentQuery = query.trim().toLowerCase();
    _applyFilter();
  }

  void _applyFilter() {
    if (isClosed) return;

    List<Map<String, dynamic>> filtered = _allBrokers.where((b) {
      final name = (b['name'] ?? '').toString().toLowerCase();
      return _currentQuery.isEmpty || name.contains(_currentQuery);
    }).toList();

    emit(FindBrokerLoadedState(
      allBrokers: List.from(_allBrokers),
      filteredBrokers: filtered,
      requestedBrokerIds: Set.from(_requestedBrokerIds),
      searchQuery: _currentQuery,
    ));
  }

  /// Sends a join request from a Driver to a Broker following all business rules.
  /// IMPORTANT: Sending a request DOES NOT add the Driver to the Broker's network.
  /// The request is created in Firestore with status = "pending".
  Future<void> sendJoinRequest({
    required DriverModel driver,
    required Map<String, dynamic> broker,
  }) async {
    final String brokerId = (broker['id'] ?? broker['uid'] ?? '').toString().trim();
    final String brokerName = (broker['name'] ?? 'Broker').toString();

    // STRICT BUSINESS RULE: Driver MUST complete Truck details before requesting a Broker
    if (!driver.isTruckDetailsComplete) {
      emit(FindBrokerErrorState(
        "Please complete your truck details before joining a Broker.",
      ));
      if (_allBrokers.isNotEmpty) _applyFilter();
      return;
    }

    // RULE 1: Driver already connected to a Broker cannot request another Broker
    if (driver.brokerId != null && driver.brokerId!.trim().isNotEmpty) {
      emit(FindBrokerErrorState(
        "You are already connected to a Broker network. You cannot request another Broker.",
      ));
      if (_allBrokers.isNotEmpty) _applyFilter();
      return;
    }

    // RULE 2: Validate Broker ID
    if (brokerId.isEmpty) {
      emit(FindBrokerErrorState("Invalid Broker ID."));
      if (_allBrokers.isNotEmpty) _applyFilter();
      return;
    }

    try {
      final brokerDoc = await _firestore.collection("Broker").doc(brokerId).get();
      if (!brokerDoc.exists) {
        emit(FindBrokerErrorState("Broker does not exist or has an invalid ID."));
        if (_allBrokers.isNotEmpty) _applyFilter();
        return;
      }

      // RULE 3: Driver cannot select himself as a Broker
      if (brokerId == driver.uid || brokerId == driver.driverId) {
        emit(FindBrokerErrorState("You cannot select yourself as a Broker."));
        if (_allBrokers.isNotEmpty) _applyFilter();
        return;
      }

      // RULE 4: Prevent duplicate active requests
      if (driver.requestStatus == 'pending' || _requestedBrokerIds.isNotEmpty) {
        final String pendingName = driver.activeRequestBrokerName ?? 'a Broker';
        emit(FindBrokerErrorState(
          "You already have a pending join request sent to $pendingName. You cannot send another request while a request is pending.",
        ));
        if (_allBrokers.isNotEmpty) _applyFilter();
        return;
      }

      emit(FindBrokerSendingRequestState(brokerId));

      // Create Join Request document in Firestore under Broker/{brokerId}/DriverRequests/{requestId}
      // Status is set to "pending". Note: driver.brokerId remains null/unchanged.
      await _firestore
          .collection("Broker")
          .doc(brokerId)
          .collection("DriverRequests")
          .doc(driver.uid)
          .set({
        'driver_id': driver.uid,
        'broker_id': brokerId,
        'driverId': driver.uid,
        'brokerId': brokerId,
        'broker_name': brokerName,
        'brokerName': brokerName,
        'status': 'pending',
        'created_at': FieldValue.serverTimestamp(),
        'createdAt': FieldValue.serverTimestamp(),
        'name': driver.name,
        'driver_name': driver.name,
        'email': driver.email,
        'driver_email': driver.email,
        'phone': driver.phone,
        'driver_phone': driver.phone,
        'vehicle_number': driver.vehicleNumber,
        'vehicle_type': driver.vehicleType,
        'driver_rating': driver.driverRating,
        'total_trips': driver.totalTrips,
        'completed_trips': driver.completedTrips,
        'cancelled_trips': driver.cancelledTrips,
      });

      // Update Driver document with active request info (without setting broker_id)
      await _firestore.collection("Driver").doc(driver.uid).update({
        'active_request_broker_id': brokerId,
        'active_request_broker_name': brokerName,
        'request_status': 'pending',
      });

      _requestedBrokerIds.add(brokerId);

      // Notify selected Broker in real time
      try {
        await NotificationService().sendNotification(
          targetCollection: 'Broker',
          recipientId: brokerId,
          type: 'driver_join_request',
          title: 'New Driver Join Request',
          body: '${driver.name} requested to join your Broker Network.',
          notificationId: 'notif_drv_join_${brokerId}_${driver.uid}',
          senderId: driver.uid,
          senderName: driver.name,
          receiverRole: 'Broker',
          additionalData: {
            'driver_id': driver.uid,
            'driver_name': driver.name,
            'vehicle_type': driver.vehicleType,
          },
        );
      } catch (_) {}

      emit(FindBrokerSuccessState(
        "Join request sent successfully to $brokerName!",
      ));

      _applyFilter();
    } catch (e) {
      emit(FindBrokerErrorState("Failed to send join request: ${e.toString()}"));
      if (_allBrokers.isNotEmpty) _applyFilter();
    }
  }

  /// Safely removes the Driver from their existing Broker Network using a Firestore transaction.
  /// Preserves historical orders, trips, and Driver profile; blocks departure during active trips.
  Future<bool> leaveBrokerNetwork({required DriverModel driver}) async {
    final currentUser = FirebaseAuth.instance.currentUser;
    if (currentUser == null || currentUser.uid != driver.uid) {
      emit(FindBrokerErrorState("Authentication mismatch. Please sign in again."));
      if (_allBrokers.isNotEmpty) _applyFilter();
      return false;
    }

    final String oldBrokerId = (driver.brokerId ?? '').trim();
    if (oldBrokerId.isEmpty) {
      emit(FindBrokerErrorState("You are not currently connected to any Broker network."));
      if (_allBrokers.isNotEmpty) _applyFilter();
      return false;
    }

    try {
      await _firestore.runTransaction((txn) async {
        final driverRef = _firestore.collection('Driver').doc(driver.uid);
        final driverSnap = await txn.get(driverRef);
        if (!driverSnap.exists) {
          throw Exception("Driver profile does not exist.");
        }

        final dData = driverSnap.data() ?? {};
        final bool hasActiveTrip = dData['has_active_ride'] == true ||
            dData['on_ride'] == true ||
            (dData['current_order_id'] ?? '').toString().trim().isNotEmpty;
        if (hasActiveTrip) {
          throw Exception(
            "You cannot leave your Broker network while you have an active trip or assigned order.",
          );
        }

        final networkRef = _firestore
            .collection('Broker')
            .doc(oldBrokerId)
            .collection('DriverNetwork')
            .doc(driver.uid);
        final reqRef = _firestore
            .collection('Broker')
            .doc(oldBrokerId)
            .collection('DriverRequests')
            .doc(driver.uid);

        final reqSnap = await txn.get(reqRef);

        txn.update(driverRef, {
          'broker_id': null,
          'brokerId': null,
          'broker_name': null,
          'network_status': 'unassigned',
          'request_status': null,
          'active_request_broker_id': null,
          'active_request_broker_name': null,
          'updated_at': FieldValue.serverTimestamp(),
        });

        txn.delete(networkRef);

        if (reqSnap.exists) {
          txn.update(reqRef, {
            'status': 'left',
            'updated_at': FieldValue.serverTimestamp(),
          });
        }
      });

      try {
        await NotificationService().sendNotification(
          targetCollection: 'Broker',
          recipientId: oldBrokerId,
          type: 'driver_left_network',
          title: 'Driver Left Network',
          body: '${driver.name} has left your Broker Network.',
          notificationId: 'notif_drv_left_${oldBrokerId}_${driver.uid}_${DateTime.now().millisecondsSinceEpoch}',
          senderId: driver.uid,
          senderName: driver.name,
          receiverRole: 'Broker',
        );
      } catch (_) {}

      _requestedBrokerIds.remove(oldBrokerId);

      emit(FindBrokerSuccessState(
        "You have left your Broker Network. You can now request to join another Broker.",
      ));
      _applyFilter();
      return true;
    } catch (e) {
      final msg = e.toString().replaceAll('Exception: ', '');
      emit(FindBrokerErrorState(msg));
      if (_allBrokers.isNotEmpty) _applyFilter();
      return false;
    }
  }
}
