// lib/Features/User Module/Models/brokerRecommendationModel.dart

class BrokerRecommendationModel {
  final int rank;
  final String brokerId;
  final String brokerName;
  final String brokerPhone;
  final String brokerLocation;
  final String brokerPhotoUrl;
  final double brokerRating;
  final int totalReviews;
  final double nearestDriverDistanceKm;
  final double? avgDriverDistanceKm;
  final int activeDriversCount;
  final int activeOrdersCount;
  final double recommendationScore;
  final double? mlScore;
  final double? priorityScore;
  final String requiredVehicleType;
  final List<String> reasonCodes;
  final List<String> recommendationTags;
  final String recommendationSummary;
  final Map<String, dynamic> actualMetrics;
  final List<String> rankingExplanation;
  final Map<String, dynamic> scoreBreakdown;
  final String distanceMetric;
  final String modelVersion;
  final bool isVerified;
  final int completedRequests;
  final int totalRequests;
  final double completionRate;
  final double acceptanceRate;
  final double? cancellationRate;
  final double? avgResponseTimeMinutes;

  BrokerRecommendationModel({
    required this.rank,
    required this.brokerId,
    required this.brokerName,
    this.brokerPhone = '',
    this.brokerLocation = '',
    this.brokerPhotoUrl = '',
    required this.brokerRating,
    this.totalReviews = 0,
    required this.nearestDriverDistanceKm,
    this.avgDriverDistanceKm,
    required this.activeDriversCount,
    this.activeOrdersCount = 0,
    required this.recommendationScore,
    this.mlScore,
    this.priorityScore,
    required this.requiredVehicleType,
    required this.reasonCodes,
    this.recommendationTags = const [],
    this.recommendationSummary = '',
    this.actualMetrics = const {},
    this.rankingExplanation = const [],
    this.scoreBreakdown = const {},
    this.distanceMetric = 'straight_line_haversine_km',
    required this.modelVersion,
    this.isVerified = false,
    this.completedRequests = 0,
    this.totalRequests = 0,
    this.completionRate = 0.0,
    this.acceptanceRate = 0.0,
    this.cancellationRate,
    this.avgResponseTimeMinutes,
  });

  factory BrokerRecommendationModel.fromJson(Map<String, dynamic> json) {
    return BrokerRecommendationModel(
      rank: (json['rank'] as num?)?.toInt() ?? 1,
      brokerId: json['broker_id']?.toString() ?? '',
      brokerName: json['broker_name']?.toString() ?? 'Broker',
      brokerPhone: json['broker_phone']?.toString() ?? '',
      brokerLocation: json['broker_location']?.toString() ?? '',
      brokerPhotoUrl: json['broker_photo_url']?.toString() ?? '',
      brokerRating: (json['broker_rating'] as num?)?.toDouble() ?? 0.0,
      totalReviews: (json['total_reviews'] as num?)?.toInt() ?? 0,
      nearestDriverDistanceKm:
          ((json['nearest_driver_distance_km'] as num?)?.toDouble() ?? 0.0).abs(),
      avgDriverDistanceKm:
          (json['avg_driver_distance_km'] as num?)?.toDouble().abs(),
      activeDriversCount: (json['active_drivers_count'] as num?)?.toInt() ?? 0,
      activeOrdersCount: (json['active_orders_count'] as num?)?.toInt() ?? 0,
      recommendationScore:
          (json['recommendation_score'] as num?)?.toDouble() ?? 0.0,
      mlScore: (json['ml_score'] as num?)?.toDouble(),
      priorityScore: (json['priority_score'] as num?)?.toDouble(),
      requiredVehicleType: json['required_vehicle_type']?.toString() ?? '',
      reasonCodes: (json['reason_codes'] as List<dynamic>?)
              ?.map((e) => e.toString())
              .toList() ??
          [],
      recommendationTags: (json['recommendation_tags'] as List<dynamic>?)
              ?.map((e) => e.toString())
              .toList() ??
          const [],
      recommendationSummary:
          json['recommendation_summary']?.toString() ?? '',
      actualMetrics:
          (json['actual_metrics'] as Map<String, dynamic>?) ?? const {},
      rankingExplanation: (json['ranking_explanation'] as List<dynamic>?)
              ?.map((e) => e.toString())
              .toList() ??
          const [],
      scoreBreakdown: (json['score_breakdown'] as Map<String, dynamic>?) ?? const {},
      distanceMetric:
          json['distance_metric']?.toString() ?? 'straight_line_haversine_km',
      modelVersion: json['model_version']?.toString() ?? '2.0.0',
      isVerified: json['is_verified'] == true,
      completedRequests: (json['completed_requests'] as num?)?.toInt() ?? 0,
      totalRequests: (json['total_requests'] as num?)?.toInt() ?? 0,
      completionRate: (json['completion_rate'] as num?)?.toDouble() ?? 0.0,
      acceptanceRate: (json['acceptance_rate'] as num?)?.toDouble() ?? 0.0,
      cancellationRate: (json['cancellation_rate'] as num?)?.toDouble(),
      avgResponseTimeMinutes:
          (json['avg_response_time_minutes'] as num?)?.toDouble(),
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'rank': rank,
      'broker_id': brokerId,
      'broker_name': brokerName,
      'broker_phone': brokerPhone,
      if (brokerLocation.isNotEmpty) 'broker_location': brokerLocation,
      if (brokerPhotoUrl.isNotEmpty) 'broker_photo_url': brokerPhotoUrl,
      'broker_rating': brokerRating,
      'total_reviews': totalReviews,
      'nearest_driver_distance_km': nearestDriverDistanceKm,
      if (avgDriverDistanceKm != null)
        'avg_driver_distance_km': avgDriverDistanceKm,
      'active_drivers_count': activeDriversCount,
      'active_orders_count': activeOrdersCount,
      'recommendation_score': recommendationScore,
      if (mlScore != null) 'ml_score': mlScore,
      if (priorityScore != null) 'priority_score': priorityScore,
      'required_vehicle_type': requiredVehicleType,
      'reason_codes': reasonCodes,
      if (recommendationTags.isNotEmpty)
        'recommendation_tags': recommendationTags,
      if (recommendationSummary.isNotEmpty)
        'recommendation_summary': recommendationSummary,
      if (actualMetrics.isNotEmpty) 'actual_metrics': actualMetrics,
      if (rankingExplanation.isNotEmpty)
        'ranking_explanation': rankingExplanation,
      if (scoreBreakdown.isNotEmpty) 'score_breakdown': scoreBreakdown,
      'distance_metric': distanceMetric,
      'model_version': modelVersion,
      'is_verified': isVerified,
      'completed_requests': completedRequests,
      'total_requests': totalRequests,
      'completion_rate': completionRate,
      'acceptance_rate': acceptanceRate,
      if (cancellationRate != null) 'cancellation_rate': cancellationRate,
      if (avgResponseTimeMinutes != null)
        'avg_response_time_minutes': avgResponseTimeMinutes,
    };
  }
}
