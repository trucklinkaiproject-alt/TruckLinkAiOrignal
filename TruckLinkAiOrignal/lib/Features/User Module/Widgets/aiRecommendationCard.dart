// lib/Features/User Module/Widgets/aiRecommendationCard.dart
import 'package:flutter/material.dart';
import 'package:trucklinkai_orignal/Core/Constants/appColors.dart';
import 'package:trucklinkai_orignal/Core/Constants/app_text_styles.dart';
import 'package:trucklinkai_orignal/Core/Theme/appTheme.dart';
import 'package:trucklinkai_orignal/Core/Theme/hciTokens.dart';
import 'package:trucklinkai_orignal/Features/User%20Module/Models/brokerRecommendationModel.dart';
import 'package:trucklinkai_orignal/Features/User%20Module/Widgets/brokerMetricRow.dart';
import 'package:trucklinkai_orignal/Features/User%20Module/bloc/getBrokerBloc/getBrokerCubit.dart';

class AiRecommendationCard extends StatefulWidget {
  final BrokerRecommendationModel recommendation;
  final VoidCallback onTap;

  /// Optional live Firestore broker map matched by [recommendation.brokerId]
  /// so rating, reviews, location, active orders, verification, and nearest
  /// distance always render instantaneously in real time.
  final Map<String, dynamic>? liveBrokerData;

  const AiRecommendationCard({
    super.key,
    required this.recommendation,
    required this.onTap,
    this.liveBrokerData,
  });

  @override
  State<AiRecommendationCard> createState() => _AiRecommendationCardState();
}

class _AiRecommendationCardState extends State<AiRecommendationCard> {
  static const Color _cobaltBlue = Color(0xFF0A4EB8);
  bool _showDetails = false;

  @override
  Widget build(BuildContext context) {
    final rec = widget.recommendation;
    final live = widget.liveBrokerData;
    final p = HciModulePalette.of(context);
    final bool isDark = p.isDark;

    // Resolve live Firestore fields over initial ML payload snapshot when present
    final String displayName = live != null
        ? (live['companyName'] ??
                live['company_name'] ??
                live['name'] ??
                live['broker_name'] ??
                rec.brokerName)
            .toString()
        : rec.brokerName;

    final double displayRating = live != null
        ? ((live['rating'] as num?)?.toDouble() ?? rec.brokerRating)
        : rec.brokerRating;

    final int displayReviews = live != null
        ? ((live['total_reviews'] as num?)?.toInt() ??
            (live['review_count'] as num?)?.toInt() ??
            (live['reviews'] as num?)?.toInt() ??
            rec.totalReviews)
        : rec.totalReviews;

    final String liveLoc =
        live != null ? GetBrokerCubit.resolveBrokerLocation(live) : '';
    final String displayLocation =
        liveLoc.isNotEmpty ? liveLoc : rec.brokerLocation;

    final String livePhoto =
        live != null ? GetBrokerCubit.resolveBrokerPhotoUrl(live) : '';
    final String displayPhoto =
        livePhoto.isNotEmpty ? livePhoto : rec.brokerPhotoUrl;

    final bool displayVerified = live != null
        ? (GetBrokerCubit.isBrokerVerified(live) || rec.isVerified)
        : rec.isVerified;

    final int displayCompletedOrders = live != null
        ? GetBrokerCubit.resolveCompletedOrdersCount(live)
        : rec.completedRequests;

    final double displayDistanceKm = live != null &&
            live['nearestDriverDistanceKm'] is num
        ? (live['nearestDriverDistanceKm'] as num).toDouble().abs()
        : rec.nearestDriverDistanceKm.abs();

    final Color badgeColor = isDark ? HciBrand.indigo : _cobaltBlue;
    final int matchPct = (rec.recommendationScore * 100).round().clamp(0, 100);

    return Padding(
      padding: const EdgeInsets.only(top: 13, bottom: 14),
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          Container(
            width: double.infinity,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(16),
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: p.aiCardGradient,
                stops: const [0.0, 0.54, 1.0],
              ),
              border: Border.all(color: p.aiCardBorder, width: 1.5),
              boxShadow: [
                BoxShadow(
                  color: isDark
                      ? const Color(0x59000000)
                      : const Color(0x1F2563EB),
                  blurRadius: 22,
                  offset: const Offset(0, 8),
                ),
              ],
            ),
            child: Material(
              color: Colors.transparent,
              borderRadius: BorderRadius.circular(16),
              child: InkWell(
                onTap: widget.onTap,
                borderRadius: BorderRadius.circular(16),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 22, 16, 14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(
                            child: BrokerMetricRow(
                              name: displayName,
                              photoUrl: displayPhoto,
                              rating: displayRating,
                              totalReviews: displayReviews,
                              location: displayLocation,
                              completedOrdersCount: displayCompletedOrders,
                              isVerified: displayVerified,
                              distanceKm: displayDistanceKm,
                              isOffline: false,
                            ),
                          ),
                          const SizedBox(width: 10),
                          SizedBox(
                            width: 48,
                            height: 48,
                            child: Stack(
                              alignment: Alignment.center,
                              children: [
                                SizedBox(
                                  width: 44,
                                  height: 44,
                                  child: CircularProgressIndicator(
                                    value: matchPct / 100.0,
                                    strokeWidth: 4,
                                    backgroundColor: p.border,
                                    valueColor: AlwaysStoppedAnimation<Color>(
                                      p.primaryAction,
                                    ),
                                  ),
                                ),
                                Text(
                                  '$matchPct%',
                                  style: AppTextStyles.display(
                                    size: 11,
                                    weight: FontWeight.w800,
                                    color: p.accent,
                                    tabular: true,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      InkWell(
                        borderRadius: BorderRadius.circular(8),
                        onTap: () =>
                            setState(() => _showDetails = !_showDetails),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(vertical: 2),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                _showDetails
                                    ? Icons.keyboard_arrow_up_rounded
                                    : Icons.keyboard_arrow_down_rounded,
                                size: 18,
                                color: p.accent,
                              ),
                              const SizedBox(width: 4),
                              Flexible(
                                child: Text(
                                  _showDetails
                                      ? 'Hide metrics & score breakdown'
                                      : 'View metrics & score breakdown',
                                  style: AppTextStyles.body(
                                    size: 12,
                                    weight: FontWeight.w700,
                                    color: p.accent,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                      if (_showDetails)
                        _buildBreakdownPanel(
                          context,
                          rec,
                          liveActiveDrivers: live != null
                              ? (live['onlineMatchingDriverCount'] as num?)
                                  ?.toInt()
                              : null,
                          liveRating: displayRating,
                          liveReviews: displayReviews,
                          liveDistanceKm: displayDistanceKm,
                        ),
                    ],
                  ),
                ),
              ),
            ),
          ),

          // ── Floating Top-Left "AI Recommendation" Pill Badge ────────────
          Positioned(
            top: -13,
            left: 14,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  colors: [badgeColor, HciBrand.blue],
                ),
                borderRadius: BorderRadius.circular(20),
                boxShadow: [
                  BoxShadow(
                    color: badgeColor.withValues(alpha: 0.25),
                    blurRadius: 8,
                    offset: const Offset(0, 2),
                  ),
                ],
              ),
              child: const Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    Icons.auto_awesome,
                    color: Colors.white,
                    size: 14,
                  ),
                  SizedBox(width: 6),
                  Text(
                    'AI Recommendation',
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 0.2,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildBreakdownPanel(
    BuildContext context,
    BrokerRecommendationModel rec, {
    int? liveActiveDrivers,
    required double liveRating,
    required int liveReviews,
    required double liveDistanceKm,
  }) {
    final theme = Theme.of(context);
    final raw = rec.actualMetrics;
    final int activeDrv = liveActiveDrivers ?? rec.activeDriversCount;

    final int? totalReq = (raw['total_requests'] as num?)?.toInt() ??
        (rec.totalRequests > 0 ? rec.totalRequests : null);
    final double? compVal = (raw['completion_rate'] as num?)?.toDouble() ??
        (totalReq != null ? rec.completionRate : null);
    final double? cancVal = (raw['cancellation_rate'] as num?)?.toDouble() ??
        (totalReq != null ? rec.cancellationRate : null);
    final double? accVal = (raw['acceptance_rate'] as num?)?.toDouble() ??
        (totalReq != null ? rec.acceptanceRate : null);
    final double? respMins = (raw['avg_response_time_minutes'] as num?)?.toDouble() ??
        rec.avgResponseTimeMinutes;

    final List<MapEntry<String, String>> metricRows = [
      MapEntry(
        'Driver Availability',
        'Online / Available ($activeDrv)',
      ),
      MapEntry(
        'Distance to Pickup',
        '${liveDistanceKm.abs().toStringAsFixed(1)} km (straight-line Haversine)',
      ),
      MapEntry(
        'Broker Rating',
        liveRating > 0 ? '${liveRating.toStringAsFixed(1)} / 5.0' : 'Not available',
      ),
      MapEntry(
        'Customer Reviews',
        liveReviews > 0 ? '$liveReviews Verified' : 'No reviews yet',
      ),
      MapEntry(
        'Completion Rate',
        compVal != null ? '${compVal.toStringAsFixed(1)}%' : 'Not available',
      ),
      MapEntry(
        'Cancellation Rate',
        cancVal != null ? '${cancVal.toStringAsFixed(1)}%' : 'Not available',
      ),
      MapEntry(
        'Acceptance Rate',
        accVal != null ? '${accVal.toStringAsFixed(1)}%' : 'Not available',
      ),
      MapEntry(
        'Response Time',
        respMins != null
            ? '${respMins.toStringAsFixed(1)} min avg'
            : 'Not tracked',
      ),
    ];

    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(top: 8),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppTheme.nestedSurface(context),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: theme.dividerColor.withValues(alpha: 0.28)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'ACTUAL VERIFIED METRICS',
            style: TextStyle(
              fontSize: 10.5,
              fontWeight: FontWeight.w800,
              letterSpacing: 0.5,
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 6),
          ...metricRows.map(
            (e) => _buildBreakdownRow(
              context,
              label: e.key,
              value: e.value,
              labelColor: theme.colorScheme.onSurfaceVariant,
              valueColor: theme.colorScheme.onSurface,
              fontSize: 11.5,
              valueFontWeight: FontWeight.w700,
            ),
          ),
          Divider(
            height: 16,
            color: theme.dividerColor.withValues(alpha: 0.35),
          ),
          Text(
            'CALCULATED RANKING SCORES (v${rec.modelVersion})',
            style: TextStyle(
              fontSize: 10.5,
              fontWeight: FontWeight.w800,
              letterSpacing: 0.5,
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 4),
          _buildBreakdownRow(
            context,
            label: 'Overall Ranking Score',
            value: '${(rec.recommendationScore * 100).toStringAsFixed(1)}%',
            labelColor: theme.colorScheme.onSurfaceVariant,
            valueColor: Appcolors.tertiaryGreen,
            fontSize: 11.5,
            valueFontSize: 12,
            valueFontWeight: FontWeight.w800,
            verticalPadding: 1,
          ),
          if (rec.mlScore != null && rec.priorityScore != null) ...[
            const SizedBox(height: 2),
            _buildBreakdownRow(
              context,
              label: 'ML Suitability / Priority Score',
              value:
                  '${(rec.mlScore! * 100).toStringAsFixed(1)}% / ${(rec.priorityScore! * 100).toStringAsFixed(1)}%',
              labelColor: theme.colorScheme.onSurfaceVariant,
              valueColor: theme.colorScheme.onSurface,
              fontSize: 11,
              valueFontWeight: FontWeight.w600,
              verticalPadding: 1,
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildBreakdownRow(
    BuildContext context, {
    required String label,
    required String value,
    required Color labelColor,
    required Color valueColor,
    required double fontSize,
    double? valueFontSize,
    required FontWeight valueFontWeight,
    double verticalPadding = 3,
  }) {
    return Padding(
      padding: EdgeInsets.symmetric(vertical: verticalPadding),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Text(
              label,
              style: TextStyle(fontSize: fontSize, color: labelColor),
            ),
          ),
          const SizedBox(width: 8),
          Flexible(
            child: Text(
              value,
              textAlign: TextAlign.end,
              style: TextStyle(
                fontSize: valueFontSize ?? fontSize,
                fontWeight: valueFontWeight,
                color: valueColor,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
