import 'dart:async';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:trucklinkai_orignal/Features/User%20Module/bloc/OrderDetailBloc/orderDetailState.dart';

class OrderDetailCubit extends Cubit<OrderDetailState> {
  OrderDetailCubit() : super(OrderDetailInitialState());

  final FirebaseFirestore firestore = FirebaseFirestore.instance;

  StreamSubscription<QuerySnapshot<Map<String, dynamic>>>? _subscription;

  void fetchOrderDetails(
    String userID, {
    String? status,
    int limit = 50,
  }) {
    if (isClosed) return;

    emit(OrderDetailLoadingState());

    // Cancel any existing listener before starting a new one
    _subscription?.cancel();

    Query<Map<String, dynamic>> query = firestore
        .collection("User")
        .doc(userID)
        .collection("Requests");

    if (status != null) {
      final norm = status.trim().toLowerCase();
      if (norm == 'completed' || norm == 'delivered') {
        query = query.where("status", whereIn: [
          "completed",
          "Completed",
          "delivered",
          "Delivered",
        ]);
      } else if (norm == 'cancelled' || norm == 'rejected') {
        query = query.where("status", whereIn: [
          "cancelled",
          "Cancelled",
          "canceled",
          "rejected",
          "Rejected",
        ]);
      } else if (norm == 'accepted') {
        query = query.where("status", whereIn: [
          "accepted",
          "Accepted",
          "confirmed",
          "assigned",
          "driver_assigned",
          "accepted_by_driver",
          "en_route",
          "in_transit",
          "picked_up",
          "arrived",
        ]);
      } else {
        query = query.where("status", isEqualTo: status);
      }
    }

    query = query.limit(limit);

    _subscription = query.snapshots().listen(
      (snapshot) {
        if (isClosed) return;

        emit(
          OrderDetailLoadedState(
            snapshot.docs.map((doc) {
              return {
                ...doc.data(),
                "id": doc.id,
              };
            }).toList(),
          ),
        );
      },
      onError: (e) {
        if (!isClosed) {
          emit(OrderDetailErrorState(e.toString()));
        }
      },
    );
  }

  @override
  Future<void> close() {
    _subscription?.cancel();
    return super.close();
  }
}