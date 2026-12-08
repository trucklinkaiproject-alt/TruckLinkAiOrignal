import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:trucklinkai_orignal/Core/Constants/appColors.dart';
import 'package:trucklinkai_orignal/Core/Utils/distanceEtaHelper.dart';
import 'package:trucklinkai_orignal/Core/Widgets/appSkeleton.dart';
import 'package:trucklinkai_orignal/Features/User%20Module/Models/brokerRecommendationModel.dart';
import 'package:trucklinkai_orignal/Features/User%20Module/Pages/brokerDetailpage.dart';
import 'package:trucklinkai_orignal/Features/User%20Module/Widgets/aiRecommendationCard.dart';
import 'package:trucklinkai_orignal/Features/User%20Module/Widgets/appBar.dart';
import 'package:trucklinkai_orignal/Features/User%20Module/bloc/CreateReqBloc/createReqcubit.dart';
import 'package:trucklinkai_orignal/Features/User%20Module/bloc/brokerRecommendationBloc/brokerRecommendationCubit.dart';
import 'package:trucklinkai_orignal/Features/User%20Module/bloc/brokerRecommendationBloc/brokerRecommendationState.dart';
import 'package:trucklinkai_orignal/Features/User%20Module/bloc/getBrokerBloc/getBrokerCubit.dart';
import 'package:trucklinkai_orignal/Features/User%20Module/bloc/getBrokerBloc/getBrokerState.dart';

class BrokerSelectionPage extends StatefulWidget {
  final String? requiredVehicleType;
  final bool autoListen;

  const BrokerSelectionPage({
    super.key,
    this.requiredVehicleType,
    this.autoListen = true,
  });

  @override
  State<BrokerSelectionPage> createState() => _BrokerSelectionPageState();
}

class _BrokerSelectionPageState extends State<BrokerSelectionPage> {
  String _effectiveVehicleType = '';
  String _lastEvaluatedBrokerSignature = '';
  bool _showOfflineBrokers = false;

  String _brokerUniqueId(Map<String, dynamic> broker) =>
      (broker['uid'] ?? broker['brokerId'] ?? broker['id'] ?? '')
          .toString()
          .trim();

  @override
  void initState() {
    super.initState();
    _effectiveVehicleType = widget.requiredVehicleType ??
        context.read<CreateReqCubit>().currentRequest?.vehicleType ??
        '';

    final recCubit = context.read<BrokerRecommendationCubit>();
    recCubit.reset();

    if (widget.autoListen) {
      final currentReq = context.read<CreateReqCubit>().currentRequest;
      final getBrokerCubit = context.read<GetBrokerCubit>();
      if (_effectiveVehicleType.isNotEmpty) {
        getBrokerCubit.listenToEligibleBrokers(
          _effectiveVehicleType,
          pickupLat: currentReq?.pickupLat,
          pickupLng: currentReq?.pickupLng,
        );
      } else {
        getBrokerCubit.fetchAllBroker();
      }
    }
  }

  String _buildEligibilitySignature(List<Map<String, dynamic>> eligibleBrokers) {
    final entries = eligibleBrokers.map((b) {
      final id = _brokerUniqueId(b);
      final drvCnt = (b['onlineMatchingDriverCount'] as num?)?.toInt() ?? 0;
      final dist =
          ((b['nearestDriverDistanceKm'] as num?)?.toDouble() ?? -1.0)
              .toStringAsFixed(1);
      final rating = ((b['rating'] as num?)?.toDouble() ?? 0.0).toStringAsFixed(1);
      final comp =
          ((b['completion_rate'] as num?)?.toDouble() ?? 0.0).toStringAsFixed(1);
      final canc =
          ((b['cancellation_rate'] as num?)?.toDouble() ?? 0.0).toStringAsFixed(1);
      return '$id:$drvCnt:$dist:$rating:$comp:$canc';
    }).toList()
      ..sort();
    return '${_effectiveVehicleType}_${entries.join("|")}';
  }

  void _evaluateAiRecommendations(List<Map<String, dynamic>> eligibleBrokers) {
    final recCubit = context.read<BrokerRecommendationCubit>();
    final Set<String> liveOnlineIds = eligibleBrokers
        .map(_brokerUniqueId)
        .where((id) => id.isNotEmpty)
        .toSet();

    // Immediately invalidate stale recommendation if its Broker/Driver went offline
    final bool stillValid =
        recCubit.validateCurrentAgainstLiveEligibleIds(liveOnlineIds);
    if (!stillValid) {
      _lastEvaluatedBrokerSignature = '';
    }

    final String signature = _buildEligibilitySignature(eligibleBrokers);
    if (signature == _lastEvaluatedBrokerSignature) return;
    _lastEvaluatedBrokerSignature = signature;

    if (eligibleBrokers.isEmpty) {
      recCubit.skipDueToNoEligibleBrokers(
        _effectiveVehicleType.isNotEmpty
            ? _effectiveVehicleType
            : 'selected vehicle',
      );
      return;
    }

    final currentReq = context.read<CreateReqCubit>().currentRequest;
    if (currentReq != null) {
      recCubit.fetchRecommendations(
        request: currentReq,
        validOnlineBrokerIds: liveOnlineIds,
      );
    }
  }

  void _retryAiRecommendations() {
    _lastEvaluatedBrokerSignature = '';
    final brokers = context.read<GetBrokerCubit>().brokers;
    _evaluateAiRecommendations(brokers);
  }

  void _openBrokerDetailFromAi(BrokerRecommendationModel rec) {
    final currentReq = context.read<CreateReqCubit>().currentRequest;
    if (currentReq != null) {
      currentReq.brokerId = rec.brokerId;
    }

    final allBrokers = context.read<GetBrokerCubit>().brokers;
    final matchIndex = allBrokers.indexWhere(
      (b) => _brokerUniqueId(b) == rec.brokerId.trim(),
    );

    final Map<String, dynamic> brokerData = matchIndex != -1
        ? allBrokers[matchIndex]
        : {
            'brokerId': rec.brokerId,
            'uid': rec.brokerId,
            'name': rec.brokerName,
            'broker_name': rec.brokerName,
            'phone': rec.brokerPhone,
            'rating': rec.brokerRating,
            'reviews': rec.totalReviews,
            'vehicleType': rec.requiredVehicleType,
            'nearest_driver_distance_km': rec.nearestDriverDistanceKm,
            'recommendation_score': rec.recommendationScore,
            'isVerified': rec.isVerified,
          };

    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => BrokerDetailPage(brokerData: brokerData),
      ),
    );
  }

  void _openBrokerDetailFromMap(Map<String, dynamic> broker) {
    final String brokerId = _brokerUniqueId(broker);
    final currentReq = context.read<CreateReqCubit>().currentRequest;
    if (currentReq != null && brokerId.isNotEmpty) {
      currentReq.brokerId = brokerId;
    }
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => BrokerDetailPage(brokerData: broker),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final bool isDark = theme.brightness == Brightness.dark;

    return Scaffold(
      backgroundColor: theme.scaffoldBackgroundColor,
      body: SafeArea(
        child: BlocListener<GetBrokerCubit, GetBrokerState>(
          listener: (context, brokerState) {
            if (brokerState is GetBrokerLoadedState) {
              _evaluateAiRecommendations(brokerState.brokers);
            }
          },
          child: SingleChildScrollView(
            physics: const BouncingScrollPhysics(),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  AppBarContainer(
                    title: 'Choose Your Broker',
                    backArrow: true,
                  ),
                  const SizedBox(height: 12),

                  // ── A. Page Header & Offline Brokers Button ──────────────
                  _buildHeaderSection(context, isDark),
                  const SizedBox(height: 18),

                  // ── Main Content Driven by Live Online/Offline State ─────
                  BlocBuilder<GetBrokerCubit, GetBrokerState>(
                    builder: (context, brokerState) {
                      if (brokerState is GetBrokerLoadingState) {
                        return _buildLoadingSkeletonList(context);
                      }

                      if (brokerState is GetBrokerErrorState) {
                        return _buildErrorBanner(
                          context,
                          'Unable to load brokers: ${brokerState.error}',
                        );
                      }

                      final cubit = context.read<GetBrokerCubit>();
                      final List<Map<String, dynamic>> rawOnline =
                          brokerState is GetBrokerLoadedState
                              ? brokerState.brokers
                              : cubit.brokers;
                      final List<Map<String, dynamic>> offlineList =
                          brokerState is GetBrokerLoadedState
                              ? brokerState.offlineBrokers
                              : cubit.offlineBrokers;

                      // D. Offline Brokers View (hides AI Top 1 and Online list)
                      if (_showOfflineBrokers) {
                        return _buildOfflineBrokersSection(
                          context,
                          offlineList,
                        );
                      }

                      // Verify online IDs strictly for AI + Remaining Online deduplication
                      final Set<String> liveOnlineIds = rawOnline
                          .map(_brokerUniqueId)
                          .where((id) => id.isNotEmpty)
                          .toSet();

                      return BlocBuilder<BrokerRecommendationCubit,
                          BrokerRecommendationState>(
                        builder: (context, aiState) {
                          BrokerRecommendationModel? topRec;
                          if (aiState is BrokerRecommendationLoadedState &&
                              aiState.recommendations.isNotEmpty) {
                            final candidateTop = aiState.recommendations.first;
                            if (liveOnlineIds.contains(candidateTop.brokerId.trim())) {
                              topRec = candidateTop;
                            }
                          }

                          final String? topRecId = topRec?.brokerId.trim();
                          final List<Map<String, dynamic>> remainingOnline = [];
                          final Set<String> seenIds = {};
                          for (final b in rawOnline) {
                            final id = _brokerUniqueId(b);
                            if (id.isEmpty ||
                                id == topRecId ||
                                seenIds.contains(id)) {
                              continue;
                            }
                            seenIds.add(id);
                            remainingOnline.add(b);
                          }

                          return Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              // ── B. AI Top Recommendation Section (Top 1 ONLY) ──
                              _buildAiTopSection(
                                context,
                                aiState: aiState,
                                validTopRec: topRec,
                                hasOfflineMatches: offlineList.isNotEmpty,
                              ),
                              const SizedBox(height: 8),

                              // ── C. Other Online Brokers Section ─────────────
                              _buildOtherOnlineSection(
                                context,
                                remainingOnline: remainingOnline,
                                hasTopRec: topRec != null,
                                hasOfflineMatches: offlineList.isNotEmpty,
                              ),
                            ],
                          );
                        },
                      );
                    },
                  ),
                  const SizedBox(height: 28),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildHeaderSection(BuildContext context, bool isDark) {
    final theme = Theme.of(context);
    final String vehicleLabel = _effectiveVehicleType.isNotEmpty
        ? _effectiveVehicleType
        : 'requested vehicle';

    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                _showOfflineBrokers
                    ? 'Offline $vehicleLabel fleets'
                    : 'Online brokers available for $vehicleLabel',
                style: TextStyle(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w600,
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 3),
              Text(
                _showOfflineBrokers
                    ? 'Drivers are currently offline or unavailable'
                    : 'Ranked live by driver availability, proximity & track record',
                style: TextStyle(
                  fontSize: 11.5,
                  color: theme.colorScheme.onSurfaceVariant.withValues(alpha: 0.8),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(width: 10),
        OutlinedButton.icon(
          key: const Key('offline_brokers_toggle_btn'),
          onPressed: () {
            setState(() {
              _showOfflineBrokers = !_showOfflineBrokers;
            });
          },
          icon: Icon(
            _showOfflineBrokers
                ? Icons.arrow_back_rounded
                : Icons.wifi_off_rounded,
            size: 16,
            color: _showOfflineBrokers
                ? Colors.white
                : Appcolors.primaryBlue,
          ),
          label: Text(
            _showOfflineBrokers ? 'Online View' : 'Offline Brokers',
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w700,
              color: _showOfflineBrokers
                  ? Colors.white
                  : Appcolors.primaryBlue,
            ),
          ),
          style: OutlinedButton.styleFrom(
            backgroundColor: _showOfflineBrokers
                ? Appcolors.primaryBlue
                : (isDark
                    ? Colors.white.withValues(alpha: 0.05)
                    : Appcolors.primaryBlue.withValues(alpha: 0.06)),
            side: BorderSide(
              color: _showOfflineBrokers
                  ? Appcolors.primaryBlue
                  : Appcolors.primaryBlue.withValues(alpha: 0.35),
            ),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildAiTopSection(
    BuildContext context, {
    required BrokerRecommendationState aiState,
    required BrokerRecommendationModel? validTopRec,
    required bool hasOfflineMatches,
  }) {
    final theme = Theme.of(context);

    if (aiState is BrokerRecommendationLoadingState) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Top Recommendation',
            style: TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w800,
              color: theme.colorScheme.onSurface,
            ),
          ),
          const SizedBox(height: 10),
          _buildAiSkeletonCard(context),
          const SizedBox(height: 14),
        ],
      );
    }

    if (validTopRec != null) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 8,
            runSpacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(
                'Top Recommendation',
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w800,
                  color: theme.colorScheme.onSurface,
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                decoration: BoxDecoration(
                  color: Appcolors.primaryBlue.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: const Text(
                  'Best Match',
                  style: TextStyle(
                    fontSize: 10.5,
                    fontWeight: FontWeight.w700,
                    color: Appcolors.primaryBlue,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          AiRecommendationCard(
            key: Key('ai_top_card_${validTopRec.brokerId}'),
            recommendation: validTopRec,
            onTap: () => _openBrokerDetailFromAi(validTopRec),
          ),
        ],
      );
    }

    if (aiState is BrokerRecommendationEmptyState) {
      return Container(
        width: double.infinity,
        margin: const EdgeInsets.only(bottom: 16),
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: theme.cardColor,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: Colors.orange.withValues(alpha: 0.35)),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: Colors.orange.withValues(alpha: 0.12),
                shape: BoxShape.circle,
              ),
              child: const Icon(
                Icons.local_shipping_outlined,
                color: Colors.orange,
                size: 20,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'No Online Broker Available for AI Recommendation',
                    style: TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w800,
                      color: theme.colorScheme.onSurface,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    aiState.message,
                    style: TextStyle(
                      fontSize: 12,
                      height: 1.4,
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                  if (hasOfflineMatches) ...[
                    const SizedBox(height: 8),
                    GestureDetector(
                      onTap: () => setState(() => _showOfflineBrokers = true),
                      child: const Text(
                        'Tap "Offline Brokers" to view matching offline fleets →',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: Appcolors.primaryBlue,
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      );
    }

    if (aiState is BrokerRecommendationErrorState) {
      return Container(
        margin: const EdgeInsets.only(bottom: 16),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        decoration: BoxDecoration(
          color: Colors.amber.withValues(alpha: 0.10),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: Colors.amber.withValues(alpha: 0.35)),
        ),
        child: Row(
          children: [
            const Icon(Icons.info_outline_rounded, color: Colors.orange, size: 18),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                aiState.error,
                style: TextStyle(
                  fontSize: 12,
                  color: theme.colorScheme.onSurface,
                ),
              ),
            ),
            if (aiState.canRetry) ...[
              const SizedBox(width: 8),
              FilledButton(
                onPressed: _retryAiRecommendations,
                style: FilledButton.styleFrom(
                  backgroundColor: Appcolors.primaryBlue,
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                  minimumSize: const Size(0, 32),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(8),
                  ),
                ),
                child: const Text(
                  'Retry AI',
                  style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700),
                ),
              ),
            ],
          ],
        ),
      );
    }

    return const SizedBox.shrink();
  }

  Widget _buildOtherOnlineSection(
    BuildContext context, {
    required List<Map<String, dynamic>> remainingOnline,
    required bool hasTopRec,
    required bool hasOfflineMatches,
  }) {
    final theme = Theme.of(context);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Other Online Brokers (${remainingOnline.length})',
          style: TextStyle(
            fontSize: 15,
            fontWeight: FontWeight.w800,
            color: theme.colorScheme.onSurface,
          ),
        ),
        const SizedBox(height: 10),
        if (remainingOnline.isEmpty)
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: theme.cardColor,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: theme.dividerColor.withValues(alpha: 0.25)),
            ),
            child: Text(
              hasTopRec
                  ? 'No other online brokers are currently available for ${_effectiveVehicleType.isNotEmpty ? _effectiveVehicleType : "this request"}.'
                  : (hasOfflineMatches
                      ? 'No eligible online brokers are available right now. Check Offline Brokers above for matching fleets.'
                      : 'No eligible online brokers are currently available for this vehicle type.'),
              style: TextStyle(
                fontSize: 12.5,
                height: 1.4,
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          )
        else
          ListView.separated(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            itemCount: remainingOnline.length,
            separatorBuilder: (context, index) => const SizedBox(height: 10),
            itemBuilder: (context, index) => _OnlineBrokerTile(
              broker: remainingOnline[index],
              vehicleType: _effectiveVehicleType,
              onSelect: () => _openBrokerDetailFromMap(remainingOnline[index]),
            ),
          ),
      ],
    );
  }

  Widget _buildOfflineBrokersSection(
    BuildContext context,
    List<Map<String, dynamic>> offlineList,
  ) {
    final theme = Theme.of(context);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Offline Brokers (${offlineList.length})',
          style: TextStyle(
            fontSize: 15.5,
            fontWeight: FontWeight.w800,
            color: theme.colorScheme.onSurface,
          ),
        ),
        const SizedBox(height: 10),
        if (offlineList.isEmpty)
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(
              color: theme.cardColor,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: theme.dividerColor.withValues(alpha: 0.25)),
            ),
            child: Text(
              'No offline brokers currently have $_effectiveVehicleType vehicles in their driver network.',
              style: TextStyle(
                fontSize: 13,
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          )
        else
          ListView.separated(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            itemCount: offlineList.length,
            separatorBuilder: (context, index) => const SizedBox(height: 10),
            itemBuilder: (context, index) => _OfflineBrokerTile(
              broker: offlineList[index],
              vehicleType: _effectiveVehicleType,
              onSelect: () => _openBrokerDetailFromMap(offlineList[index]),
            ),
          ),
      ],
    );
  }

  Widget _buildAiSkeletonCard(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: theme.cardColor,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: theme.dividerColor.withValues(alpha: 0.25)),
      ),
      child: const Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              ShimmerBox(width: 115, height: 24, borderRadius: BorderRadius.all(Radius.circular(20))),
              Spacer(),
              ShimmerBox(width: 78, height: 24, borderRadius: BorderRadius.all(Radius.circular(20))),
            ],
          ),
          SizedBox(height: 14),
          Row(
            children: [
              ShimmerBox(width: 46, height: 46, shape: BoxShape.circle),
              SizedBox(width: 12),
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  ShimmerBox(width: 150, height: 16),
                  SizedBox(height: 6),
                  ShimmerBox(width: 100, height: 12),
                ],
              ),
            ],
          ),
          SizedBox(height: 14),
          ShimmerBox(width: double.infinity, height: 40, borderRadius: BorderRadius.all(Radius.circular(12))),
          SizedBox(height: 12),
          ShimmerBox(width: double.infinity, height: 14),
          SizedBox(height: 6),
          ShimmerBox(width: 220, height: 14),
        ],
      ),
    );
  }

  Widget _buildLoadingSkeletonList(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _buildAiSkeletonCard(context),
        const SizedBox(height: 16),
        const ShimmerBox(width: 160, height: 16),
        const SizedBox(height: 12),
        const OrderCardSkeleton(),
        const OrderCardSkeleton(),
      ],
    );
  }

  Widget _buildErrorBanner(BuildContext context, String msg) {
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: Colors.red.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: Colors.red.withValues(alpha: 0.25)),
      ),
      child: Row(
        children: [
          const Icon(Icons.error_outline_rounded, color: Colors.red),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              msg,
              style: const TextStyle(fontSize: 13, color: Colors.red),
            ),
          ),
        ],
      ),
    );
  }
}

class _OnlineBrokerTile extends StatelessWidget {
  final Map<String, dynamic> broker;
  final String vehicleType;
  final VoidCallback onSelect;

  const _OnlineBrokerTile({
    required this.broker,
    required this.vehicleType,
    required this.onSelect,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final String name = (broker['companyName'] ??
            broker['company_name'] ??
            broker['name'] ??
            broker['broker_name'] ??
            'Broker')
        .toString();
    final String initial = name.trim().isNotEmpty ? name.trim()[0].toUpperCase() : 'B';
    final bool verified = broker['isVerified'] == true || broker['is_verified'] == true;
    final double rating = (broker['rating'] as num?)?.toDouble() ?? 0.0;
    final int reviews = (broker['total_reviews'] as num?)?.toInt() ??
        (broker['reviews'] as num?)?.toInt() ??
        0;
    final int onlineDrivers =
        (broker['onlineMatchingDriverCount'] as num?)?.toInt() ?? 0;
    final double? distKm = (broker['nearestDriverDistanceKm'] as num?)?.toDouble();

    final String vehicleLabel = vehicleType.isNotEmpty
        ? '$onlineDrivers $vehicleType available'
        : '$onlineDrivers online available';

    return Material(
      color: theme.cardColor,
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        onTap: onSelect,
        borderRadius: BorderRadius.circular(16),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: theme.dividerColor.withValues(alpha: 0.28),
            ),
          ),
          child: Row(
            children: [
              CircleAvatar(
                radius: 21,
                backgroundColor: Appcolors.primaryBlue.withValues(alpha: 0.12),
                child: Text(
                  initial,
                  style: const TextStyle(
                    color: Appcolors.primaryBlue,
                    fontSize: 16,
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
                            name,
                            style: TextStyle(
                              fontSize: 14.5,
                              fontWeight: FontWeight.w700,
                              color: theme.colorScheme.onSurface,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        if (verified) ...[
                          const SizedBox(width: 4),
                          const Icon(
                            Icons.verified_rounded,
                            size: 15,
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
                        if (rating > 0)
                          Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Icon(Icons.star_rounded, size: 14, color: Color(0xFFFFB300)),
                              const SizedBox(width: 2),
                              Text(
                                reviews > 0
                                    ? '${rating.toStringAsFixed(1)} ($reviews)'
                                    : rating.toStringAsFixed(1),
                                style: TextStyle(
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w600,
                                  color: theme.colorScheme.onSurface,
                                ),
                              ),
                            ],
                          ),
                        Text(
                          vehicleLabel,
                          style: const TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w600,
                            color: Appcolors.tertiaryGreen,
                          ),
                        ),
                        if (distKm != null)
                          Text(
                            DistanceEtaHelper.formatApproximateDistance(distKm),
                            style: TextStyle(
                              fontSize: 11.5,
                              color: theme.colorScheme.onSurfaceVariant,
                            ),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                decoration: BoxDecoration(
                  color: Appcolors.primaryBlue.withValues(alpha: 0.10),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: const Text(
                  'Select',
                  style: TextStyle(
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
    );
  }
}

class _OfflineBrokerTile extends StatelessWidget {
  final Map<String, dynamic> broker;
  final String vehicleType;
  final VoidCallback onSelect;

  const _OfflineBrokerTile({
    required this.broker,
    required this.vehicleType,
    required this.onSelect,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final String name = (broker['companyName'] ??
            broker['company_name'] ??
            broker['name'] ??
            broker['broker_name'] ??
            'Broker')
        .toString();
    final String initial = name.trim().isNotEmpty ? name.trim()[0].toUpperCase() : 'B';
    final double rating = (broker['rating'] as num?)?.toDouble() ?? 0.0;

    return Material(
      color: theme.cardColor.withValues(alpha: 0.85),
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        onTap: onSelect,
        borderRadius: BorderRadius.circular(16),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: theme.dividerColor.withValues(alpha: 0.25),
            ),
          ),
          child: Row(
            children: [
              CircleAvatar(
                radius: 20,
                backgroundColor: Colors.grey.withValues(alpha: 0.18),
                child: Text(
                  initial,
                  style: TextStyle(
                    color: theme.colorScheme.onSurfaceVariant,
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      name,
                      style: TextStyle(
                        fontSize: 14.5,
                        fontWeight: FontWeight.w700,
                        color: theme.colorScheme.onSurface,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    const SizedBox(height: 4),
                    Wrap(
                      spacing: 8,
                      runSpacing: 2,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        if (rating > 0)
                          Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Icon(Icons.star_rounded, size: 14, color: Color(0xFFFFB300)),
                              const SizedBox(width: 2),
                              Text(
                                rating.toStringAsFixed(1),
                                style: TextStyle(
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w600,
                                  color: theme.colorScheme.onSurface,
                                ),
                              ),
                            ],
                          ),
                        Text(
                          vehicleType.isNotEmpty
                              ? '$vehicleType in fleet'
                              : 'Matching fleet',
                          style: TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w600,
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                        const Text(
                          '• Offline',
                          style: TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w600,
                            color: Colors.grey,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Icon(
                Icons.chevron_right_rounded,
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
