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
  int _activeRequestToken = 0;

  /// Returns the single Top-1 eligible recommendation if currently valid, else null.
  BrokerRecommendationModel? get topRecommendation =>
      currentRecommendations.isNotEmpty ? currentRecommendations.first : null;

  /// Skips AI inference completely when live pre-filtering confirms zero eligible
  /// online brokers exist for the selected vehicle type.
  void skipDueToNoEligibleBrokers(String vehicleType) {
    _activeRequestToken++;
    currentRecommendations = [];
    emit(BrokerRecommendationEmptyState(
      message:
          "No suitable broker available online with an active '$vehicleType' driver right now. "
          "You can check Offline Brokers or try another vehicle type.",
    ));
  }

  /// Synchronizes any cached recommendation against the latest live online eligible
  /// broker IDs so stale offline/unavailable brokers are never left visible.
  /// Returns true if the current Top-1 recommendation remains valid, false if cleared.
  bool validateCurrentAgainstLiveEligibleIds(Set<String> validOnlineBrokerIds) {
    if (currentRecommendations.isEmpty) return true;
    final currentTopId = currentRecommendations.first.brokerId.trim();
    if (!validOnlineBrokerIds.contains(currentTopId)) {
      _activeRequestToken++;
      currentRecommendations = [];
      return false;
    }
    return true;
  }

  Future<void> fetchRecommendations({
    required UserRequestDataModel request,
    Set<String>? validOnlineBrokerIds,
    List<Map<String, dynamic>>? fallbackOnlineBrokers,
  }) async {
    final int requestToken = ++_activeRequestToken;

    if (validOnlineBrokerIds != null && validOnlineBrokerIds.isEmpty) {
      skipDueToNoEligibleBrokers(request.vehicleType);
      return;
    }

    emit(BrokerRecommendationLoadingState(
      message: "Evaluating live drivers & ranking the best broker...",
    ));

    try {
      final recs = await _apiService.getRecommendations(
        request: request,
        onColdStartRetry: () {
          if (isClosed || requestToken != _activeRequestToken) return;
          emit(BrokerRecommendationLoadingState(
            message: "Waking up the AI engine (first request after idle can take up to a minute)...",
          ));
        },
      );
      if (isClosed || requestToken != _activeRequestToken) {
        return; // Discard stale response from superseded request
      }

      // Enforce mandatory live eligibility guard; keep up to the top 3 ranked
      final eligibleRecs = recs.where((r) {
        final id = r.brokerId.trim();
        if (id.isEmpty) return false;
        if (validOnlineBrokerIds != null && !validOnlineBrokerIds.contains(id)) {
          return false;
        }
        return true;
      }).toList();

      // Best-first: [0] is featured, [1..2] are labelled alternatives.
      final List<BrokerRecommendationModel> topOne =
          eligibleRecs.take(3).toList();

      currentRecommendations = topOne;

      if (topOne.isEmpty) {
        emit(BrokerRecommendationEmptyState(
          message:
              "No suitable online broker with an active '${request.vehicleType}' driver is currently available nearby. "
              "Please review other brokers or check again shortly.",
        ));
      } else {
        emit(BrokerRecommendationLoadedState(recommendations: topOne));
      }
    } on TimeoutException catch (te) {
      if (isClosed || requestToken != _activeRequestToken) return;
      currentRecommendations = [];
      AppLogger.warn(
        "BrokerRecommendationCubit timeout: $te (Render cold start)",
        "BrokerRecommendationCubit",
      );
      emit(BrokerRecommendationErrorState(
        error: "AI engine is waking up. You can tap retry or choose from Other Online Brokers below.",
        canRetry: true,
      ));
    } catch (e, stack) {
      if (isClosed || requestToken != _activeRequestToken) return;
      currentRecommendations = [];
      AppLogger.error(
        "BrokerRecommendationCubit error fetching recommendations",
        e,
        stack,
        "BrokerRecommendationCubit",
      );
      emit(BrokerRecommendationErrorState(
        error: "AI recommendation service is temporarily unavailable. All verified online brokers remain selectable below.",
        canRetry: true,
      ));
    }
  }

  void reset() {
    _activeRequestToken++;
    currentRecommendations = [];
    emit(BrokerRecommendationInitialState());
  }
}
