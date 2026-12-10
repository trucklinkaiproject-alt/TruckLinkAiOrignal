// test/brokerRecommendation_test.dart
import 'package:flutter_test/flutter_test.dart';
import 'package:trucklinkai_orignal/Core/Services/recommendationApiService.dart';
import 'package:trucklinkai_orignal/Features/User%20Module/Models/brokerRecommendationModel.dart';
import 'package:trucklinkai_orignal/Features/User%20Module/Models/userRequestDataModel.dart';
import 'package:trucklinkai_orignal/Features/User%20Module/bloc/brokerRecommendationBloc/brokerRecommendationCubit.dart';
import 'package:trucklinkai_orignal/Features/User%20Module/bloc/brokerRecommendationBloc/brokerRecommendationState.dart';

class MockRecommendationApiService implements RecommendationApiService {
  @override
  Future<bool> warmUp() async => true;

  List<BrokerRecommendationModel> mockResults = [];
  bool shouldThrow = false;

  @override
  Future<List<BrokerRecommendationModel>> getRecommendations({
    required UserRequestDataModel request,
    Duration timeout = const Duration(seconds: 45),
    void Function()? onColdStartRetry,
  }) async {
    if (shouldThrow) {
      throw Exception("Network connection failed");
    }
    return mockResults;
  }

  @override
  Future<bool> checkHealth() async {
    return !shouldThrow;
  }
}

void main() {
  group('BrokerRecommendationModel Serialization', () {
    test('correctly parses JSON from FastAPI recommendation endpoint', () {
      final json = {
        'rank': 1,
        'broker_id': 'broker_001',
        'broker_name': 'Premier Logistics',
        'broker_phone': '+923001234567',
        'broker_rating': 4.85,
        'total_reviews': 42,
        'nearest_driver_distance_km': 8.5,
        'active_drivers_count': 3,
        'recommendation_score': 0.942,
        'required_vehicle_type': 'Shahzore',
        'reason_codes': ['DRIVER_CLOSE_PROXIMITY', 'HIGH_COMPLETION_RATE'],
        'model_version': '1.0.0',
      };

      final model = BrokerRecommendationModel.fromJson(json);

      expect(model.rank, 1);
      expect(model.brokerId, 'broker_001');
      expect(model.brokerName, 'Premier Logistics');
      expect(model.brokerRating, 4.85);
      expect(model.totalReviews, 42);
      expect(model.nearestDriverDistanceKm, 8.5);
      expect(model.activeDriversCount, 3);
      expect(model.recommendationScore, 0.942);
      expect(model.requiredVehicleType, 'Shahzore');
      expect(model.reasonCodes, contains('DRIVER_CLOSE_PROXIMITY'));
      expect(model.modelVersion, '1.0.0');

      final mapped = model.toMap();
      expect(mapped['broker_id'], 'broker_001');
      expect(mapped['rank'], 1);
    });

    test('handles missing or null values gracefully without throwing', () {
      final json = <String, dynamic>{};
      final model = BrokerRecommendationModel.fromJson(json);

      expect(model.rank, 1);
      expect(model.brokerId, '');
      expect(model.brokerName, 'Broker');
      expect(model.brokerRating, 0.0);
      expect(model.nearestDriverDistanceKm, 0.0);
      expect(model.reasonCodes, isEmpty);
      expect(model.rankingExplanation, isEmpty);
      expect(model.distanceMetric, 'straight_line_haversine_km');
    });

    test('parses v2 explainability fields cleanly while remaining backward compatible', () {
      final json = {
        'rank': 1,
        'broker_id': 'broker_v2',
        'broker_name': 'Khyber Haulage',
        'broker_rating': 4.7,
        'total_reviews': 14,
        'nearest_driver_distance_km': 6.4,
        'avg_driver_distance_km': 9.8,
        'active_drivers_count': 3,
        'recommendation_score': 0.8912,
        'ml_score': 0.91,
        'priority_score': 0.878,
        'required_vehicle_type': 'Truck',
        'reason_codes': ['MULTIPLE_VEHICLES_AVAILABLE', 'DRIVER_CLOSE_PROXIMITY'],
        'ranking_explanation': ['Online broker with 3 available Truck driver(s).'],
        'score_breakdown': {'final_score': 0.8912},
        'distance_metric': 'straight_line_haversine_km',
        'model_version': '2.0.0',
        'cancellation_rate': 4.5,
        'avg_response_time_minutes': 12.0,
      };

      final model = BrokerRecommendationModel.fromJson(json);
      expect(model.modelVersion, '2.0.0');
      expect(model.avgDriverDistanceKm, 9.8);
      expect(model.mlScore, 0.91);
      expect(model.priorityScore, 0.878);
      expect(model.cancellationRate, 4.5);
      expect(model.avgResponseTimeMinutes, 12.0);
      expect(model.rankingExplanation.length, 1);
      expect(model.scoreBreakdown['final_score'], 0.8912);
    });
  });

  group('BrokerRecommendationCubit', () {
    late MockRecommendationApiService mockApi;
    late BrokerRecommendationCubit cubit;
    late UserRequestDataModel testRequest;

    setUp(() {
      mockApi = MockRecommendationApiService();
      cubit = BrokerRecommendationCubit(apiService: mockApi);
      testRequest = UserRequestDataModel(
        userUid: 'user_123',
        pickupCity: 'Lahore',
        dropCity: 'Islamabad',
        pickupComp: 'Gulberg III',
        dropComp: 'F-7 Markaz',
        itemType: 'Furniture',
        additionalInfo: '',
        weight: 500,
        quantity: 10,
        orderId: 'ord_123',
        orderNo: 'TL-100',
        vehicleType: 'Shahzore',
        pickupLat: 31.5204,
        pickupLng: 74.3587,
        dropLat: 33.6844,
        dropLng: 73.0479,
        status: 'pending',
        date: '2026-10-31',
      );
    });

    tearDown(() {
      cubit.close();
    });

    test('initial state is BrokerRecommendationInitialState', () {
      expect(cubit.state, isA<BrokerRecommendationInitialState>());
    });

    test('emits LoadedState when recommendations are returned', () async {
      mockApi.mockResults = [
        BrokerRecommendationModel(
          rank: 1,
          brokerId: 'b_1',
          brokerName: 'Fast Cargo',
          brokerRating: 4.9,
          nearestDriverDistanceKm: 5.2,
          activeDriversCount: 2,
          recommendationScore: 0.96,
          requiredVehicleType: 'Shahzore',
          reasonCodes: ['DRIVER_CLOSE_PROXIMITY'],
          modelVersion: '1.0.0',
        ),
      ];

      expectLater(
        cubit.stream,
        emitsInOrder([
          isA<BrokerRecommendationLoadingState>(),
          isA<BrokerRecommendationLoadedState>(),
        ]),
      );

      await cubit.fetchRecommendations(request: testRequest);
      expect(cubit.currentRecommendations.length, 1);
    });

    test('keeps up to the top 3 ranked eligible brokers, best first', () async {
      BrokerRecommendationModel rec(int rank, String id) => BrokerRecommendationModel(
            rank: rank,
            brokerId: id,
            brokerName: 'Broker $id',
            brokerRating: 4.5,
            nearestDriverDistanceKm: rank * 2.0,
            activeDriversCount: 1,
            recommendationScore: 1.0 - rank / 10,
            requiredVehicleType: 'Shahzore',
            reasonCodes: const [],
            modelVersion: '1.0.0',
          );
      mockApi.mockResults = [rec(1, 'b1'), rec(2, 'b2'), rec(3, 'b3'), rec(4, 'b4')];

      await cubit.fetchRecommendations(
        request: testRequest,
        validOnlineBrokerIds: {'b1', 'b3', 'b4'},
      );

      expect(cubit.currentRecommendations.map((r) => r.brokerId).toList(),
          ['b1', 'b3', 'b4']);
      expect(cubit.topRecommendation?.brokerId, 'b1');
    });

    test('emits EmptyState when API returns zero recommendations', () async {
      mockApi.mockResults = [];

      expectLater(
        cubit.stream,
        emitsInOrder([
          isA<BrokerRecommendationLoadingState>(),
          isA<BrokerRecommendationEmptyState>(),
        ]),
      );

      await cubit.fetchRecommendations(request: testRequest);
      expect(cubit.currentRecommendations, isEmpty);
    });

    test('emits ErrorState when network request fails', () async {
      mockApi.shouldThrow = true;

      expectLater(
        cubit.stream,
        emitsInOrder([
          isA<BrokerRecommendationLoadingState>(),
          isA<BrokerRecommendationErrorState>(),
        ]),
      );

      await cubit.fetchRecommendations(request: testRequest);
      expect(cubit.currentRecommendations, isEmpty);
    });

    test('skipDueToNoEligibleBrokers emits EmptyState without calling API', () {
      cubit.skipDueToNoEligibleBrokers('Truck');
      expect(cubit.currentRecommendations, isEmpty);
      expect(cubit.state, isA<BrokerRecommendationEmptyState>());
      final state = cubit.state as BrokerRecommendationEmptyState;
      expect(state.message, contains('No suitable broker available'));
    });

    test('UserRequestDataModel serializes non-PII recommendation snapshot fields cleanly', () {
      testRequest.brokerId = 'brk_selected';
      testRequest.recommendedBrokerId = 'brk_selected';
      testRequest.candidateBrokerIds = ['brk_selected', 'brk_alt'];
      testRequest.recommendationSnapshot = {
        'active_drivers_count': 2,
        'nearest_driver_distance_km': 4.5,
        'broker_rating': 4.8,
      };
      final map = testRequest.toMap();
      expect(map['selected_broker_id'], 'brk_selected');
      expect(map['was_ai_recommended'], isTrue);
      expect(map['candidate_broker_ids'], ['brk_selected', 'brk_alt']);
      expect(map['recommendation_snapshot']['nearest_driver_distance_km'], 4.5);
    });
  });
}
