// lib/Features/User Module/Widgets/aiRecommendationCard.dart
import 'package:flutter/material.dart';
import 'package:trucklinkai_orignal/Core/Constants/appColors.dart';
import 'package:trucklinkai_orignal/Core/Theme/appTheme.dart';
import 'package:trucklinkai_orignal/Core/Utils/distanceEtaHelper.dart';
import 'package:trucklinkai_orignal/Features/User%20Module/Models/brokerRecommendationModel.dart';

class AiRecommendationCard extends StatefulWidget {
  final BrokerRecommendationModel recommendation;
  final VoidCallback onTap;

  const AiRecommendationCard({
    super.key,
    required this.recommendation,
    required this.onTap,
  });

  @override
  State<AiRecommendationCard> createState() => _AiRecommendationCardState();
}

class _AiRecommendationCardState extends State<AiRecommendationCard> {
  bool _showDetails = false;

  String _formatReason(String code) {
    switch (code) {
      case 'DRIVER_CLOSE_PROXIMITY':
      case 'NEARBY_ACTIVE_DRIVER':
        return 'Nearby Driver';
      case 'HIGH_COMPLETION_RATE':
        return 'High Completion';
      case 'TOP_RATED_BROKER':
        return 'Top Rated';
      case 'MULTIPLE_VEHICLES_AVAILABLE':
      case 'MATCHING_DRIVERS_AVAILABLE':
        return 'Driver Available';
      case 'VERIFIED_CUSTOMER_REVIEWS':
        return 'Verified Reviews';
      case 'LOW_CANCELLATION_RATE':
        return 'Low Cancellation';
      case 'HIGH_ACCEPTANCE_RATE':
        return 'Fast Response';
      case 'REQUIRED_VEHICLE_VERIFIED':
        return 'Matching Vehicle';
      default:
        return 'Verified Fleet';
    }
  }

  List<String> _buildDisplayTags() {
    final rec = widget.recommendation;
    if (rec.recommendationTags.isNotEmpty) {
      return rec.recommendationTags;
    }
    // Fallback constructed strictly from verified numeric values
    final List<String> tags = [
      'Online',
      rec.activeDriversCount > 1
          ? '${rec.activeDriversCount} Drivers Available'
          : 'Driver Available',
      if (rec.requiredVehicleType.isNotEmpty) '${rec.requiredVehicleType} Match',
      '${rec.nearestDriverDistanceKm.abs().toStringAsFixed(1)} km Away',
    ];
    if (rec.brokerRating > 0) {
      tags.add('${rec.brokerRating.toStringAsFixed(1)} ★ Rating');
    }
    if (rec.totalRequests > 0) {
      tags.add('${rec.completionRate.round()}% Completion');
    }
    if (rec.totalReviews > 0) {
      tags.add(
        '${rec.totalReviews} ${rec.totalReviews == 1 ? 'Review' : 'Reviews'}',
      );
    }
    if (rec.totalRequests > 0 && rec.cancellationRate != null) {
      tags.add('${rec.cancellationRate!.round()}% Cancellation');
    }
    if (rec.totalRequests > 0) {
      tags.add('${rec.acceptanceRate.round()}% Acceptance');
    }
    if (tags.length <= 4 && rec.reasonCodes.isNotEmpty) {
      for (final c in rec.reasonCodes.take(3)) {
        final label = _formatReason(c);
        if (!tags.contains(label)) tags.add(label);
      }
    }
    return tags;
  }

  String _buildSummarySentence() {
    final rec = widget.recommendation;
    if (rec.recommendationSummary.trim().isNotEmpty) {
      return rec.recommendationSummary.trim();
    }
    final dist = rec.nearestDriverDistanceKm.abs().toStringAsFixed(1);
    final veh = rec.requiredVehicleType.isNotEmpty ? rec.requiredVehicleType : 'matching';
    final List<String> pts = [
      'has ${rec.activeDriversCount > 1 ? "${rec.activeDriversCount} available $veh drivers" : "an available $veh driver"} $dist km away',
    ];
    if (rec.totalRequests > 0 && rec.completionRate >= 75) {
      pts.add('a ${rec.completionRate.round()}% completion rate');
    }
    if (rec.brokerRating > 0) {
      pts.add('a ${rec.brokerRating.toStringAsFixed(1)} ★ rating');
    }
    if (pts.length == 1) {
      return 'Recommended because this Broker ${pts[0]}.';
    }
    if (pts.length == 2) {
      return 'Recommended because this Broker ${pts[0]} and ${pts[1]}.';
    }
    return 'Recommended because this Broker ${pts[0]}, ${pts[1]}, and ${pts[2]}.';
  }

  @override
  Widget build(BuildContext context) {
    final rec = widget.recommendation;
    final theme = Theme.of(context);
    final bool isDark = theme.brightness == Brightness.dark;
    final int matchPercent = (rec.recommendationScore * 100).round().clamp(0, 100);
    final String initial = rec.brokerName.trim().isNotEmpty
        ? rec.brokerName.trim()[0].toUpperCase()
        : 'B';
    final List<String> tags = _buildDisplayTags();
    final String summary = _buildSummarySentence();

    final Color borderColor = Appcolors.primaryBlue.withValues(alpha: isDark ? 0.45 : 0.30);
    final Color chipBg = isDark
        ? Colors.white.withValues(alpha: 0.06)
        : Appcolors.primaryBlue.withValues(alpha: 0.06);
    final Color chipBorder = isDark
        ? Colors.white.withValues(alpha: 0.12)
        : Appcolors.primaryBlue.withValues(alpha: 0.14);

    return Container(
      margin: const EdgeInsets.only(bottom: 16),
      decoration: BoxDecoration(
        color: theme.cardColor,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: borderColor, width: 1.5),
        boxShadow: [
          BoxShadow(
            color: Appcolors.primaryBlue.withValues(alpha: isDark ? 0.12 : 0.08),
            blurRadius: 16,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // ── Header: Single AI Recommended Label & Match Score ────────
            SizedBox(
              width: double.infinity,
              child: Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 8,
                runSpacing: 6,
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                    decoration: BoxDecoration(
                      color: Appcolors.primaryBlue,
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: const Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.auto_awesome_rounded, color: Colors.white, size: 13),
                        SizedBox(width: 5),
                        Text(
                          'AI Recommended',
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                            letterSpacing: 0.2,
                          ),
                        ),
                      ],
                    ),
                  ),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                    decoration: BoxDecoration(
                      color: Appcolors.tertiaryGreen.withValues(alpha: isDark ? 0.20 : 0.12),
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(
                          Icons.analytics_outlined,
                          size: 13,
                          color: Appcolors.tertiaryGreen,
                        ),
                        const SizedBox(width: 4),
                        Text(
                          '$matchPercent% Match',
                          style: const TextStyle(
                            color: Appcolors.tertiaryGreen,
                            fontSize: 11.5,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 14),

            // ── Broker Identity & Verified Rating ────────────────────────
            Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                CircleAvatar(
                  radius: 23,
                  backgroundColor: Appcolors.primaryBlue.withValues(alpha: 0.14),
                  child: Text(
                    initial,
                    style: const TextStyle(
                      color: Appcolors.primaryBlue,
                      fontSize: 18,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Flexible(
                            child: Text(
                              rec.brokerName,
                              style: TextStyle(
                                fontSize: 16.5,
                                fontWeight: FontWeight.w800,
                                color: theme.colorScheme.onSurface,
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          if (rec.isVerified) ...[
                            const SizedBox(width: 6),
                            const Icon(
                              Icons.verified_rounded,
                              size: 17,
                              color: Appcolors.primaryBlue,
                            ),
                          ],
                        ],
                      ),
                      const SizedBox(height: 4),
                      Wrap(
                        spacing: 8,
                        runSpacing: 2,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          if (rec.brokerRating > 0)
                            Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                const Icon(
                                  Icons.star_rounded,
                                  size: 16,
                                  color: Color(0xFFFFB300),
                                ),
                                const SizedBox(width: 3),
                                Text(
                                  rec.brokerRating.toStringAsFixed(1),
                                  style: TextStyle(
                                    fontSize: 12.5,
                                    fontWeight: FontWeight.w700,
                                    color: theme.colorScheme.onSurface,
                                  ),
                                ),
                                if (rec.totalReviews > 0)
                                  Text(
                                    ' (${rec.totalReviews} ${rec.totalReviews == 1 ? 'review' : 'reviews'})',
                                    style: TextStyle(
                                      fontSize: 11.5,
                                      color: theme.colorScheme.onSurfaceVariant,
                                    ),
                                  ),
                              ],
                            )
                          else
                            Text(
                              'No ratings yet',
                              style: TextStyle(
                                fontSize: 12,
                                color: theme.colorScheme.onSurfaceVariant,
                              ),
                            ),
                          if (rec.completedRequests > 0)
                            Text(
                              '• ${rec.completedRequests} completed',
                              style: TextStyle(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w600,
                                color: theme.colorScheme.onSurfaceVariant,
                              ),
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),

            // ── Primary Availability & Distance Strip ────────────────────
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              decoration: BoxDecoration(
                color: AppTheme.nestedSurface(context),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Row(
                      children: [
                        const Icon(
                          Icons.near_me_rounded,
                          size: 16,
                          color: Appcolors.primaryBlue,
                        ),
                        const SizedBox(width: 6),
                        Flexible(
                          child: Text(
                            DistanceEtaHelper.formatApproximateDistance(
                              rec.nearestDriverDistanceKm,
                            ).replaceFirst('~', ''),
                            style: TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w700,
                              color: theme.colorScheme.onSurface,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ],
                    ),
                  ),
                  Container(
                    height: 18,
                    width: 1,
                    color: theme.dividerColor.withValues(alpha: 0.4),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Row(
                      children: [
                        const Icon(
                          Icons.local_shipping_rounded,
                          size: 16,
                          color: Appcolors.tertiaryGreen,
                        ),
                        const SizedBox(width: 6),
                        Flexible(
                          child: Text(
                            '${rec.activeDriversCount} ${rec.requiredVehicleType} online',
                            style: TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w700,
                              color: theme.colorScheme.onSurface,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),

            // ── Grounded Natural-Language Recommendation Summary ──────────
            Text(
              summary,
              style: TextStyle(
                fontSize: 12.5,
                height: 1.4,
                color: theme.colorScheme.onSurface.withValues(alpha: 0.88),
              ),
            ),
            const SizedBox(height: 10),

            // ── Compact Actual-Metric Explanation Tags ───────────────────
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: tags.map((tag) {
                return Container(
                  padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                  decoration: BoxDecoration(
                    color: chipBg,
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: chipBorder),
                  ),
                  child: Text(
                    tag,
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                      color: theme.colorScheme.onSurface,
                    ),
                  ),
                );
              }).toList(),
            ),

            // ── Expandable Actual Metrics & Ranking Breakdown ────────────
            const SizedBox(height: 10),
            InkWell(
              borderRadius: BorderRadius.circular(8),
              onTap: () => setState(() => _showDetails = !_showDetails),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      _showDetails
                          ? Icons.keyboard_arrow_up_rounded
                          : Icons.keyboard_arrow_down_rounded,
                      size: 18,
                      color: Appcolors.primaryBlue,
                    ),
                    const SizedBox(width: 4),
                    Flexible(
                      child: Text(
                        _showDetails
                            ? 'Hide metrics & score breakdown'
                            : 'View metrics & score breakdown',
                        style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: Appcolors.primaryBlue,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),

            if (_showDetails) _buildBreakdownPanel(context, rec),

            const SizedBox(height: 14),

            // ── Select Broker CTA ────────────────────────────────────────
            SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                onPressed: widget.onTap,
                icon: const Icon(Icons.check_circle_outline_rounded, size: 18),
                label: const Text(
                  'Select Broker',
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                style: FilledButton.styleFrom(
                  backgroundColor: Appcolors.primaryBlue,
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(vertical: 13),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildBreakdownPanel(
    BuildContext context,
    BrokerRecommendationModel rec,
  ) {
    final theme = Theme.of(context);
    final actual = rec.actualMetrics;
    final bool hasOrders =
        (actual['total_requests'] as num?)?.toInt() != null
            ? (actual['total_requests'] as num).toInt() > 0
            : rec.totalRequests > 0;

    final String ratingText = rec.brokerRating > 0
        ? '${rec.brokerRating.toStringAsFixed(1)} / 5.0'
        : 'Not available';
    final String compText =
        hasOrders ? '${rec.completionRate.toStringAsFixed(1)}%' : 'Not available';
    final String revText = rec.totalReviews > 0
        ? '${rec.totalReviews} verified ${rec.totalReviews == 1 ? 'review' : 'reviews'}'
        : 'Not available';
    final String cancText = (hasOrders && rec.cancellationRate != null)
        ? '${rec.cancellationRate!.toStringAsFixed(1)}%'
        : 'Not available';
    final String accText =
        hasOrders ? '${rec.acceptanceRate.toStringAsFixed(1)}%' : 'Not available';

    final List<MapEntry<String, String>> metricRows = [
      MapEntry(
        'Driver availability',
        'Online / Available (${rec.activeDriversCount})',
      ),
      MapEntry('Required vehicle', rec.requiredVehicleType),
      MapEntry(
        'Straight-line distance',
        '${rec.nearestDriverDistanceKm.toStringAsFixed(1)} km',
      ),
      MapEntry('Broker rating', ratingText),
      MapEntry('Completion rate', compText),
      MapEntry('Verified reviews', revText),
      MapEntry('Cancellation rate', cancText),
      MapEntry('Acceptance rate', accText),
    ];

    return Container(
      margin: const EdgeInsets.only(top: 8),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppTheme.nestedSurface(context),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: theme.dividerColor.withValues(alpha: 0.25)),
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
              style: TextStyle(
                fontSize: fontSize,
                color: labelColor,
              ),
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
