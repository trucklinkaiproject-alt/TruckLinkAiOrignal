// lib/Features/User Module/bloc/brokerRecommendationBloc/brokerRecommendationCubit.dart
import 'dart:async';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:trucklinkai_orignal/Core/Services/appLogger.dart';
import 'package:trucklinkai_orignal/Core/Services/recommendationApiService.dart';
import 'package:trucklinkai_orignal/Features/User%20Module/Models/brokerRecommendationModel.dart';
import 'package:trucklinkai_orignal/Features/User%20Module/Models/userRequestDataModel.dart';
import 'package:trucklinkai_orignal/Features/User%20Module/bloc/brokerRecommendationBloc/brokerRecommendationState.dart';

class BrokerRecommendationCubit extends Cubit<BrokerRecommendationState> {
  final RecommendationApiService _apiService;

  BrokerRecommendationCubit({RecommendationApiService? apiService})
      : _apiService = apiService ?? RecommendationApiService(),
        super(BrokerRecommendationInitialState());

  List<BrokerRecommendationModel> currentRecommendations = [];

  /// Skips AI inference completely when pre-filtering confirms zero eligible brokers
  /// exist for the selected vehicle type (Module 5 Scenario A).
  void skipDueToNoEligibleBrokers(String vehicleType) {
    currentRecommendations = [];
    emit(BrokerRecommendationEmptyState(
      message:
          "No suitable broker available for the selected vehicle type.\n"
          "Currently, no broker has an available driver for '$vehicleType'. "
          "Please try another vehicle type or check again later.",
    ));
  }

  Future<void> fetchRecommendations({
    required UserRequestDataModel request,
  }) async {
    emit(BrokerRecommendationLoadingState(
      message: "Evaluating eligible brokers (scoring drivers & fleet readiness)...",
    ));

    try {
      final recs = await _apiService.getRecommendations(request: request);

      currentRecommendations = recs;

      if (recs.isEmpty) {
        emit(BrokerRecommendationEmptyState(
          message:
              "No suitable broker available for the selected vehicle type.\n"
              "Currently, no broker has an available ${request.vehicleType} driver nearby. "
              "Please try another vehicle type or check again later.",
        ));
      } else {
        emit(BrokerRecommendationLoadedState(recommendations: recs));
      }
    } on TimeoutException catch (te) {
      AppLogger.warn(
        "BrokerRecommendationCubit timeout: $te (Render free tier cold start)",
        "BrokerRecommendationCubit",
      );
      emit(BrokerRecommendationErrorState(
        error: "AI engine is waking up from sleep. Please tap retry in a moment.",
        canRetry: true,
      ));
    } catch (e, stack) {
      AppLogger.error(
        "BrokerRecommendationCubit error fetching recommendations",
        e,
        stack,
        "BrokerRecommendationCubit",
      );
      emit(BrokerRecommendationErrorState(
        error: "AI recommendation service is unavailable. Showing all verified online brokers.",
        canRetry: true,
      ));
    }
  }

  void reset() {
    currentRecommendations = [];
    emit(BrokerRecommendationInitialState());
  }
}
