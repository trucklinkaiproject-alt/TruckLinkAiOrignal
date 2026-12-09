import 'package:flutter/material.dart';
import 'package:trucklinkai_orignal/Core/Constants/appColors.dart';

/// Shared responsive broker summary row used across the Top-1 AI Recommendation
/// card and the Online/Offline Broker list cards on [BrokerSelectionPage].
class BrokerMetricRow extends StatelessWidget {
  final String name;
  final String photoUrl;
  final double rating;
  final int totalReviews;
  final String location;
  final int activeOrdersCount;
  final int? completedOrdersCount;
  final bool isVerified;
  final double? distanceKm;
  final bool isOffline;
  final String? offlineStatusLabel;

  const BrokerMetricRow({
    super.key,
    required this.name,
    this.photoUrl = '',
    required this.rating,
    required this.totalReviews,
    required this.location,
    this.activeOrdersCount = 0,
    this.completedOrdersCount,
    required this.isVerified,
    this.distanceKm,
    this.isOffline = false,
    this.offlineStatusLabel,
  });

  static const Color _cobaltBlue = Color(0xFF0A4EB8);

  String _formatDistanceKm(double km) {
    if (!km.isFinite) return 'N/A';
    final double safeKm = km.abs();
    if (safeKm == 0.0) return '0.0 km';
    if (safeKm < 0.1) return '0.1 km';
    return '${safeKm.toStringAsFixed(1)} km';
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final bool isDark = theme.brightness == Brightness.dark;
    final Color brandBlue = isDark ? Appcolors.primaryBlue : _cobaltBlue;
    final Color avatarBg = isOffline
        ? (isDark ? Colors.white.withValues(alpha: 0.14) : const Color(0xFF64748B))
        : brandBlue;
    final Color dividerColor =
        theme.dividerColor.withValues(alpha: isDark ? 0.35 : 0.70);

    final String trimmedName = name.trim().isNotEmpty ? name.trim() : 'Broker';
    final String initial = trimmedName[0].toUpperCase();
    final String reviewLabel = totalReviews == 1 ? 'review' : 'reviews';
    final String locText =
        location.trim().isNotEmpty ? location.trim() : 'Pakistan';
    final int displayCompleted = completedOrdersCount ?? activeOrdersCount;
    final String ordersLabel = displayCompleted == 1
        ? '1 Completed Order'
        : '$displayCompleted Completed Orders';

    final String effectiveOfflineLabel =
        (offlineStatusLabel != null && offlineStatusLabel!.trim().isNotEmpty)
            ? offlineStatusLabel!.trim()
            : 'Offline';
    final bool isOnRideOffline = isOffline && effectiveOfflineLabel == 'On Ride';
    final String distPrimary = isOnRideOffline
        ? 'On Ride'
        : (distanceKm != null
            ? _formatDistanceKm(distanceKm!)
            : (isOffline ? effectiveOfflineLabel : 'N/A'));
    final String distSub = isOnRideOffline
        ? 'active trip'
        : (distanceKm != null
            ? 'to driver'
            : (isOffline ? 'unavailable' : 'live GPS'));

    return LayoutBuilder(
      builder: (context, constraints) {
        final bool isWide = constraints.maxWidth >= 580;

        if (isWide) {
          return Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Expanded(
                flex: 34,
                child: Row(
                  children: [
                    _buildAvatar(avatarBg, initial, photoUrl),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            trimmedName,
                            style: TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w800,
                              color: theme.colorScheme.onSurface,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          const SizedBox(height: 4),
                          Wrap(
                            spacing: 12,
                            runSpacing: 4,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              _buildRatingInline(
                                context,
                                rating: rating,
                                totalReviews: totalReviews,
                                reviewLabel: reviewLabel,
                              ),
                              _buildLocationInline(context, locText),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              _verticalDivider(dividerColor),
              Expanded(
                flex: 22,
                child: Center(
                  child: _buildOrdersBadge(
                    context,
                    ordersLabel: ordersLabel,
                    iconColor: isOffline
                        ? theme.colorScheme.onSurfaceVariant
                        : brandBlue,
                  ),
                ),
              ),
              _verticalDivider(dividerColor),
              Expanded(
                flex: 16,
                child: Center(
                  child: _buildVerifiedBadge(
                    context,
                    isVerified: isVerified,
                  ),
                ),
              ),
              _verticalDivider(dividerColor),
              Expanded(
                flex: 18,
                child: Center(
                  child: _buildDistanceBlock(
                    context,
                    primary: distPrimary,
                    sub: distSub,
                    iconColor: isOnRideOffline
                        ? Appcolors.primaryBlue
                        : (isOffline
                            ? theme.colorScheme.onSurfaceVariant
                            : brandBlue),
                  ),
                ),
              ),
            ],
          );
        }

        // Compact mobile layout (< 580px): full width for identity on Tier 1,
        // adaptive metric strip below divider (wraps cleanly under high font scale)
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                _buildAvatar(avatarBg, initial, photoUrl),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        trimmedName,
                        style: TextStyle(
                          fontSize: 15.5,
                          fontWeight: FontWeight.w800,
                          color: theme.colorScheme.onSurface,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      const SizedBox(height: 3),
                      Wrap(
                        spacing: 10,
                        runSpacing: 3,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          _buildRatingInline(
                            context,
                            rating: rating,
                            totalReviews: totalReviews,
                            reviewLabel: reviewLabel,
                          ),
                          _buildLocationInline(context, locText),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ),
            Divider(height: 18, thickness: 1, color: dividerColor),
            Wrap(
              spacing: 14,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                _buildOrdersBadge(
                  context,
                  ordersLabel: ordersLabel,
                  iconColor: isOffline
                      ? theme.colorScheme.onSurfaceVariant
                      : brandBlue,
                ),
                _buildVerifiedBadge(
                  context,
                  isVerified: isVerified,
                ),
                _buildDistanceBlock(
                  context,
                  primary: distPrimary,
                  sub: distSub,
                  iconColor: isOnRideOffline
                      ? Appcolors.primaryBlue
                      : (isOffline
                          ? theme.colorScheme.onSurfaceVariant
                          : brandBlue),
                ),
              ],
            ),
          ],
        );
      },
    );
  }

  Widget _verticalDivider(Color color) {
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 10),
      width: 1,
      height: 36,
      color: color,
    );
  }

  Widget _buildAvatar(Color bg, String initial, String url) {
    final bool hasImage =
        url.isNotEmpty && (url.startsWith('http://') || url.startsWith('https://'));
    return CircleAvatar(
      radius: 23,
      backgroundColor: bg,
      backgroundImage: hasImage ? NetworkImage(url) : null,
      onBackgroundImageError: hasImage ? (_, _) {} : null,
      child: hasImage
          ? null
          : Text(
              initial,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 19,
                fontWeight: FontWeight.w800,
              ),
            ),
    );
  }

  Widget _buildRatingInline(
    BuildContext context, {
    required double rating,
    required int totalReviews,
    required String reviewLabel,
  }) {
    final theme = Theme.of(context);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        const Icon(Icons.star_rounded, size: 16, color: Color(0xFFF5A623)),
        const SizedBox(width: 3),
        Text(
          rating.toStringAsFixed(1),
          style: TextStyle(
            fontSize: 12.5,
            fontWeight: FontWeight.w800,
            color: theme.colorScheme.onSurface,
          ),
        ),
        const SizedBox(width: 3),
        Flexible(
          child: Text(
            '($totalReviews $reviewLabel)',
            style: TextStyle(
              fontSize: 12,
              color: theme.colorScheme.onSurfaceVariant,
            ),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ),
      ],
    );
  }

  Widget _buildLocationInline(BuildContext context, String locText) {
    final theme = Theme.of(context);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(
          Icons.location_on,
          size: 14,
          color: theme.colorScheme.onSurface,
        ),
        const SizedBox(width: 3),
        Flexible(
          child: Text(
            locText,
            style: TextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.w500,
              color: theme.colorScheme.onSurfaceVariant,
            ),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ),
      ],
    );
  }

  Widget _buildOrdersBadge(
    BuildContext context, {
    required String ordersLabel,
    required Color iconColor,
  }) {
    final theme = Theme.of(context);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(Icons.local_shipping_rounded, size: 17, color: iconColor),
        const SizedBox(width: 6),
        Flexible(
          child: Text(
            ordersLabel,
            style: TextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.w600,
              color: theme.colorScheme.onSurface,
            ),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ),
      ],
    );
  }

  Widget _buildVerifiedBadge(
    BuildContext context, {
    required bool isVerified,
  }) {
    final theme = Theme.of(context);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(
          isVerified ? Icons.verified_user_rounded : Icons.gpp_maybe_outlined,
          size: 17,
          color: isVerified
              ? Appcolors.tertiaryGreen
              : theme.colorScheme.onSurfaceVariant,
        ),
        const SizedBox(width: 5),
        Flexible(
          child: Text(
            isVerified ? 'Verified' : 'Unverified',
            style: TextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.w700,
              color: isVerified
                  ? Appcolors.tertiaryGreen
                  : theme.colorScheme.onSurfaceVariant,
            ),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ),
      ],
    );
  }

  Widget _buildDistanceBlock(
    BuildContext context, {
    required String primary,
    required String sub,
    required Color iconColor,
  }) {
    final theme = Theme.of(context);
    return Row(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Icon(Icons.near_me_rounded, size: 16, color: iconColor),
        const SizedBox(width: 5),
        Flexible(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                primary,
                style: TextStyle(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w800,
                  color: theme.colorScheme.onSurface,
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              Text(
                sub,
                style: TextStyle(
                  fontSize: 11,
                  color: theme.colorScheme.onSurfaceVariant,
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ],
          ),
        ),
      ],
    );
  }
}
