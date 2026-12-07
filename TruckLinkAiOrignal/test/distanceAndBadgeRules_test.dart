import 'package:flutter_test/flutter_test.dart';
import 'package:trucklinkai_orignal/Core/Utils/distanceEtaHelper.dart';
import 'package:trucklinkai_orignal/Features/User%20Module/Models/brokerRecommendationModel.dart';

void main() {
  group('Global non-negative distance rules', () {
    test('negative formatted distances always become positive', () {
      expect(DistanceEtaHelper.formatApproximateDistance(-0.3), '~0.3 km away');
      expect(DistanceEtaHelper.formatApproximateDistance(-2.5), '~2.5 km away');
      expect(DistanceEtaHelper.formatApproximateDistance(-10.0), '~10.0 km away');
    });

    test('positive and zero distances remain accurate and non-negative', () {
      expect(DistanceEtaHelper.formatApproximateDistance(0.3), '~0.3 km away');
      expect(DistanceEtaHelper.formatApproximateDistance(0.0), '~0.0 km away');
      expect(DistanceEtaHelper.formatApproximateDistance(0.04), '~0.1 km away');
    });

    test('invalid or NaN distances return Distance Unavailable', () {
      expect(
        DistanceEtaHelper.formatApproximateDistance(double.nan),
        'Distance Unavailable',
      );
      expect(
        DistanceEtaHelper.formatApproximateDistance(double.infinity),
        'Distance Unavailable',
      );
      expect(
        DistanceEtaHelper.distanceKm(
          fromLat: null,
          fromLng: 74.35,
          toLat: 31.52,
          toLng: 74.35,
        ),
        isNull,
      );
      expect(
        DistanceEtaHelper.distanceKm(
          fromLat: 0.0,
          fromLng: 0.0,
          toLat: 31.52,
          toLng: 74.35,
        ),
        isNull,
      );
    });

    test('formatDuration handles negative distance via abs()', () {
      expect(DistanceEtaHelper.formatDuration(-20.0), '30 min');
      expect(DistanceEtaHelper.formatDuration(20.0), '30 min');
      expect(DistanceEtaHelper.formatDuration(double.nan), 'Unavailable');
    });

    test('BrokerRecommendationModel.fromJson normalizes negative distance to non-negative', () {
      final model = BrokerRecommendationModel.fromJson({
        'rank': 1,
        'broker_id': 'b1',
        'broker_name': 'Test Broker',
        'broker_rating': 4.8,
        'nearest_driver_distance_km': -4.2,
        'active_drivers_count': 2,
        'recommendation_score': 0.9,
        'required_vehicle_type': 'Truck',
        'reason_codes': ['nearby'],
        'model_version': '1.0',
      });
      expect(model.nearestDriverDistanceKm, 4.2);
    });
  });
}
