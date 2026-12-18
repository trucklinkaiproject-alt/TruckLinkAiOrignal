import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:trucklinkai_orignal/Core/Constants/appColors.dart';
import 'package:trucklinkai_orignal/Core/Constants/app_text_styles.dart';
import 'package:trucklinkai_orignal/Core/Theme/hciTokens.dart';
import 'package:trucklinkai_orignal/Core/Widgets/appSkeleton.dart';
import 'package:trucklinkai_orignal/Core/Widgets/hciComponents.dart';
import 'package:trucklinkai_orignal/Features/User%20Module/Models/brokerRecommendationModel.dart';
import 'package:trucklinkai_orignal/Features/User%20Module/Pages/brokerDetailpage.dart';
import 'package:trucklinkai_orignal/Features/User%20Module/Widgets/aiRecommendationCard.dart';
import 'package:trucklinkai_orignal/Features/User%20Module/Widgets/brokerMetricRow.dart';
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
  static const Color _cobaltBlue = Color(0xFF0A4EB8);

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

  Map<String, dynamic> _buildNonPiiBrokerSnapshot({
    Map<String, dynamic>? brokerMap,
    BrokerRecommendationModel? aiRec,
  }) {
    final map = brokerMap ?? const <String, dynamic>{};
    return {
      'active_drivers_count': aiRec?.activeDriversCount ??
          (map['onlineMatchingDriverCount'] as num?)?.toInt() ??
          0,
      'nearest_driver_distance_km': aiRec?.nearestDriverDistanceKm ??
          (map['nearestDriverDistanceKm'] as num?)?.toDouble(),
      'avg_driver_distance_km': aiRec?.avgDriverDistanceKm,
      'broker_rating': aiRec?.brokerRating ??
          (map['rating'] as num?)?.toDouble() ??
          (map['overall_rating'] as num?)?.toDouble() ??
          0.0,
      'total_reviews': aiRec?.totalReviews ??
          (map['total_reviews'] as num?)?.toInt() ??
          (map['reviews'] as num?)?.toInt() ??
          0,
      'total_requests': aiRec?.totalRequests ??
          (map['total_requests'] as num?)?.toInt(),
      'completed_requests': aiRec?.completedRequests ??
          (map['completed_requests'] as num?)?.toInt() ??
          0,
      'accepted_requests': (map['accepted_requests'] as num?)?.toInt() ?? 0,
      'cancelled_requests': (map['cancelled_requests'] as num?)?.toInt() ?? 0,
      'acceptance_rate': aiRec?.acceptanceRate ??
          (map['acceptance_rate'] as num?)?.toDouble() ??
          0.0,
      'completion_rate': aiRec?.completionRate ??
          (map['completion_rate'] as num?)?.toDouble() ??
          0.0,
      'cancellation_rate': aiRec?.cancellationRate ??
          (map['cancellation_rate'] as num?)?.toDouble() ??
          0.0,
      'avg_response_time_minutes': aiRec?.avgResponseTimeMinutes,
      'is_verified': aiRec?.isVerified ?? (map['isVerified'] == true),
      if (aiRec != null) ...{
        'ml_score': aiRec.mlScore,
        'priority_score': aiRec.priorityScore,
        'recommendation_score': aiRec.recommendationScore,
        'model_version': aiRec.modelVersion,
      },
    };
  }

  void _openBrokerDetailFromAi(BrokerRecommendationModel rec) {
    final currentReq = context.read<CreateReqCubit>().currentRequest;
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
            'city': rec.brokerLocation,
            'location': rec.brokerLocation,
            'profile_image_url': rec.brokerPhotoUrl,
            'rating': rec.brokerRating,
            'reviews': rec.totalReviews,
            'vehicleType': rec.requiredVehicleType,
            'nearest_driver_distance_km': rec.nearestDriverDistanceKm,
            'recommendation_score': rec.recommendationScore,
            'isVerified': rec.isVerified,
          };

    if (currentReq != null) {
      currentReq.brokerId = rec.brokerId;
      currentReq.recommendedBrokerId = rec.brokerId;
      currentReq.candidateBrokerIds = allBrokers
          .map(_brokerUniqueId)
          .where((id) => id.isNotEmpty)
          .toList();
      currentReq.recommendationSnapshot = _buildNonPiiBrokerSnapshot(
        brokerMap: matchIndex != -1 ? allBrokers[matchIndex] : null,
        aiRec: rec,
      );
    }

    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => BrokerDetailPage(brokerData: brokerData),
      ),
    );
  }

  void _openBrokerDetailFromMap(
    Map<String, dynamic> broker, {
    bool isOffline = false,
  }) {
    final String brokerId = _brokerUniqueId(broker);
    final currentReq = context.read<CreateReqCubit>().currentRequest;
    if (currentReq != null && brokerId.isNotEmpty) {
      currentReq.brokerId = brokerId;
      final onlineBrokers = context.read<GetBrokerCubit>().brokers;
      final topRec = context.read<BrokerRecommendationCubit>().topRecommendation;
      currentReq.recommendedBrokerId = topRec?.brokerId;
      currentReq.candidateBrokerIds = onlineBrokers
          .map(_brokerUniqueId)
          .where((id) => id.isNotEmpty)
          .toList();
      currentReq.recommendationSnapshot = _buildNonPiiBrokerSnapshot(
        brokerMap: broker,
        aiRec: (topRec != null && topRec.brokerId.trim() == brokerId)
            ? topRec
            : null,
      );
    }
    final Map<String, dynamic> detailPayload = isOffline
        ? {...broker, 'isOfflineContext': true}
        : broker;
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => BrokerDetailPage(brokerData: detailPayload),
      ),
    );
  }

  Map<String, dynamic>? _findMatchingBroker(
    List<Map<String, dynamic>> list,
    String brokerId,
  ) {
    final target = brokerId.trim();
    for (final b in list) {
      if (_brokerUniqueId(b) == target) return b;
    }
    return null;
  }

  List<Map<String, dynamic>> _dedupeBrokers(List<Map<String, dynamic>> source) {
    final List<Map<String, dynamic>> result = [];
    final Set<String> seen = {};
    for (final b in source) {
      final id = _brokerUniqueId(b);
      if (id.isEmpty || seen.contains(id)) continue;
      seen.add(id);
      result.add(b);
    }
    return result;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final bool isDark = theme.brightness == Brightness.dark;

    return Scaffold(
      body: HciModuleCanvas(
        child: BlocListener<GetBrokerCubit, GetBrokerState>(
          listener: (context, brokerState) {
            if (brokerState is GetBrokerLoadedState) {
              _evaluateAiRecommendations(brokerState.brokers);
            }
          },
          child: Column(
            children: [
              // ── Top Banner Header ("Choose Broker" + subtitle) ─────────
              _buildTopHeader(context, isDark),

              // ── Scrollable Body ────────────────────────────────────────
              Expanded(
                child: SingleChildScrollView(
                  physics: const BouncingScrollPhysics(),
                  padding:
                      const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
                  child: Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 960),
                      child: BlocBuilder<GetBrokerCubit, GetBrokerState>(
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
                          final List<Map<String, dynamic>> onlineList =
                              _dedupeBrokers(
                            brokerState is GetBrokerLoadedState
                                ? brokerState.brokers
                                : cubit.brokers,
                          );
                          final List<Map<String, dynamic>> offlineList =
                              _dedupeBrokers(
                            brokerState is GetBrokerLoadedState
                                ? brokerState.offlineBrokers
                                : cubit.offlineBrokers,
                          );

                          final Set<String> liveOnlineIds = onlineList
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
                                if (liveOnlineIds
                                    .contains(candidateTop.brokerId.trim())) {
                                  topRec = candidateTop;
                                }
                              }

                              final Map<String, dynamic>? liveTopBroker =
                                  topRec != null
                                      ? _findMatchingBroker(
                                          onlineList, topRec.brokerId)
                                      : null;

                              final Set<String> aiRecommendedIds = {
                                if (topRec != null &&
                                    topRec.brokerId.trim().isNotEmpty)
                                  topRec.brokerId.trim(),
                              };
                              // AI ranks #2 and #3 (audit ML-04): listed first
                              // among the other online brokers, with a label.
                              final Map<String, int> aiRankById = {};
                              if (topRec != null &&
                                  aiState is BrokerRecommendationLoadedState) {
                                int rank = 2;
                                for (final r in aiState.recommendations.skip(1)) {
                                  final id = r.brokerId.trim();
                                  if (rank > 3) break;
                                  if (id.isEmpty ||
                                      !liveOnlineIds.contains(id) ||
                                      aiRecommendedIds.contains(id) ||
                                      aiRankById.containsKey(id)) {
                                    continue;
                                  }
                                  aiRankById[id] = rank++;
                                }
                              }
                              final List<Map<String, dynamic>>
                                  remainingOnlineList = onlineList
                                      .where((b) => !aiRecommendedIds
                                          .contains(_brokerUniqueId(b)))
                                      .toList()
                                    ..sort((a, b) {
                                      final ra = aiRankById[_brokerUniqueId(a)] ?? 99;
                                      final rb = aiRankById[_brokerUniqueId(b)] ?? 99;
                                      return ra.compareTo(rb);
                                    });

                              return Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  // 1. AI Recommendation Section (hidden in Offline tab)
                                  if (!_showOfflineBrokers) ...[
                                    _buildAiTopSection(
                                      context,
                                      aiState: aiState,
                                      validTopRec: topRec,
                                      liveTopBroker: liveTopBroker,
                                      hasOfflineMatches: offlineList.isNotEmpty,
                                    ),
                                    const SizedBox(height: 6),
                                  ],

                                  // 2. Segmented Online (N) / Offline (M) Switch Bar
                                  _buildSegmentedTabs(
                                    context,
                                    isDark: isDark,
                                    onlineCount: remainingOnlineList.length,
                                    offlineCount: offlineList.length,
                                  ),
                                  const SizedBox(height: 16),

                                  // 3. Active Broker List (Online or Offline)
                                  if (_showOfflineBrokers)
                                    _buildBrokersList(
                                      context,
                                      brokers: offlineList,
                                      isOfflineList: true,
                                    )
                                  else
                                    _buildBrokersList(
                                      context,
                                      brokers: remainingOnlineList,
                                      isOfflineList: false,
                                      hasAiRecommendation: topRec != null,
                                      aiRankById: aiRankById,
                                    ),

                                  const SizedBox(height: 16),

                                  // 4. Bottom Grounded Info Callout Banner
                                  _buildBottomInfoBanner(
                                    context,
                                    isDark: isDark,
                                    validTopRec: topRec,
                                    liveTopBroker: liveTopBroker,
                                    onlineCount: remainingOnlineList.length,
                                    offlineCount: offlineList.length,
                                  ),
                                  const SizedBox(height: 20),
                                ],
                              );
                            },
                          );
                        },
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildTopHeader(BuildContext context, bool isDark) {
    final p = HciModulePalette.of(context);

    return Container(
      width: double.infinity,
      decoration: BoxDecoration(
        gradient: p.headerGradient,
        border: const Border(
          bottom: BorderSide(color: Color(0x1FFFFFFF)),
        ),
        boxShadow: const [
          BoxShadow(
            color: Color(0x240D2342),
            blurRadius: 12,
            offset: Offset(0, 4),
          ),
        ],
      ),
      child: SafeArea(
        bottom: false,
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 960),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 12, 16, 12),
              child: Row(
                children: [
                  InkWell(
                    borderRadius: BorderRadius.circular(10),
                    onTap: () => Navigator.maybePop(context),
                    child: Container(
                      width: 36,
                      height: 36,
                      decoration: BoxDecoration(
                        color: const Color(0x24FFFFFF),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: const Icon(
                        Icons.arrow_back_rounded,
                        color: Colors.white,
                        size: 18,
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Container(
                    width: 36,
                    height: 36,
                    decoration: BoxDecoration(
                      color: const Color(0x1FFFFFFF),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: const Icon(
                      Icons.local_shipping_rounded,
                      size: 19,
                      color: Color(0xFFBAE6FD),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          'Choose Broker',
                          style: AppTextStyles.display(
                            size: 18,
                            weight: FontWeight.w800,
                            color: Colors.white,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          'Find the best broker for your logistics needs',
                          style: AppTextStyles.body(
                            size: 11.5,
                            color: Colors.white.withValues(alpha: 0.78),
                          ),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildSegmentedTabs(
    BuildContext context, {
    required bool isDark,
    required int onlineCount,
    required int offlineCount,
  }) {
    final Color activeBlue = isDark ? Appcolors.primaryBlue : _cobaltBlue;
    final Color trackBg = isDark
        ? Colors.white.withValues(alpha: 0.06)
        : const Color(0xFFEDF2FA);
    final Color trackBorder = isDark
        ? Colors.white.withValues(alpha: 0.12)
        : const Color(0xFFD6E2F5);

    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: trackBg,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: trackBorder),
      ),
      child: Row(
        children: [
          Expanded(
            child: _SegmentTabButton(
              key: const Key('online_brokers_toggle_btn'),
              selected: !_showOfflineBrokers,
              activeColor: activeBlue,
              icon: Icons.wifi_rounded,
              label: 'Online Brokers ($onlineCount)',
              onTap: () {
                if (_showOfflineBrokers) {
                  setState(() => _showOfflineBrokers = false);
                }
              },
            ),
          ),
          Expanded(
            child: _SegmentTabButton(
              key: const Key('offline_brokers_toggle_btn'),
              selected: _showOfflineBrokers,
              activeColor: activeBlue,
              icon: Icons.visibility_off_outlined,
              label: 'Offline Brokers ($offlineCount)',
              onTap: () {
                if (!_showOfflineBrokers) {
                  setState(() => _showOfflineBrokers = true);
                }
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildAiTopSection(
    BuildContext context, {
    required BrokerRecommendationState aiState,
    required BrokerRecommendationModel? validTopRec,
    required Map<String, dynamic>? liveTopBroker,
    required bool hasOfflineMatches,
  }) {
    final theme = Theme.of(context);

    if (aiState is BrokerRecommendationLoadingState) {
      return Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: _buildAiAnalyzingCard(
          context,
          statusMessage: aiState.message,
        ),
      );
    }

    if (validTopRec != null) {
      return AiRecommendationCard(
        key: Key('ai_top_card_${validTopRec.brokerId}'),
        recommendation: validTopRec,
        liveBrokerData: liveTopBroker,
        onTap: () => _openBrokerDetailFromAi(validTopRec),
      );
    }

    if (aiState is BrokerRecommendationEmptyState) {
      return Container(
        width: double.infinity,
        margin: const EdgeInsets.only(bottom: 14),
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: theme.cardColor,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: Colors.orange.withValues(alpha: 0.38)),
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
                        'Tap "Offline Brokers" below to view matching offline fleets →',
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
        margin: const EdgeInsets.only(bottom: 14),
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

  Widget _buildBrokersList(
    BuildContext context, {
    required List<Map<String, dynamic>> brokers,
    required bool isOfflineList,
    bool hasAiRecommendation = false,
    Map<String, int> aiRankById = const {},
  }) {
    final theme = Theme.of(context);
    final String vehLabel =
        _effectiveVehicleType.isNotEmpty ? _effectiveVehicleType : 'this';

    if (brokers.isEmpty) {
      return Container(
        width: double.infinity,
        padding: const EdgeInsets.all(20),
        decoration: BoxDecoration(
          color: theme.cardColor,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: theme.dividerColor.withValues(alpha: 0.3)),
        ),
        child: Text(
          isOfflineList
              ? 'No offline brokers currently have $vehLabel vehicles in their network.'
              : (hasAiRecommendation
                  ? 'The best available broker for $vehLabel is featured above in AI Recommended.'
                  : 'No online brokers are currently available for $vehLabel.'),
          style: TextStyle(
            fontSize: 13,
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
      );
    }

    return ListView.separated(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      itemCount: brokers.length,
      separatorBuilder: (_, _) => const SizedBox(height: 12),
      itemBuilder: (context, index) {
        final card = _BrokerListCard(
          key: ValueKey('choose_broker_${_brokerUniqueId(brokers[index])}'),
          broker: brokers[index],
          isOffline: isOfflineList,
          onTap: () => _openBrokerDetailFromMap(
            brokers[index],
            isOffline: isOfflineList,
          ),
        );
        final int? aiRank = aiRankById[_brokerUniqueId(brokers[index])];
        if (aiRank == null) return card;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.only(left: 4, bottom: 6),
              child: Row(
                children: [
                  Icon(Icons.auto_awesome,
                      size: 14, color: theme.colorScheme.primary),
                  const SizedBox(width: 4),
                  Text(
                    'AI alternative #$aiRank',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: theme.colorScheme.primary,
                    ),
                  ),
                ],
              ),
            ),
            card,
          ],
        );
      },
    );
  }

  Widget _buildBottomInfoBanner(
    BuildContext context, {
    required bool isDark,
    required BrokerRecommendationModel? validTopRec,
    required Map<String, dynamic>? liveTopBroker,
    required int onlineCount,
    required int offlineCount,
  }) {
    final theme = Theme.of(context);
    final Color brandBlue = isDark ? Appcolors.primaryBlue : _cobaltBlue;
    final String vehLabel = _effectiveVehicleType.isNotEmpty
        ? _effectiveVehicleType
        : 'matching';

    String infoText;
    if (_showOfflineBrokers) {
      infoText = offlineCount > 0
          ? 'Showing $offlineCount offline broker${offlineCount == 1 ? '' : 's'} with $vehLabel vehicles registered in their fleet whose drivers are currently offline or unavailable.'
          : 'No offline brokers with $vehLabel vehicles were found right now.';
    } else if (validTopRec != null) {
      final int liveDrivers = liveTopBroker != null
          ? ((liveTopBroker['onlineMatchingDriverCount'] as num?)?.toInt() ??
              validTopRec.activeDriversCount)
          : validTopRec.activeDriversCount;
      final double liveNearestKm = (liveTopBroker != null &&
              liveTopBroker['nearestDriverDistanceKm'] is num)
          ? (liveTopBroker['nearestDriverDistanceKm'] as num).toDouble().abs()
          : validTopRec.nearestDriverDistanceKm.abs();
      final double avgKm = (validTopRec.avgDriverDistanceKm ?? liveNearestKm).abs();

      infoText =
          'Online broker with $liveDrivers available $vehLabel driver(s). '
          'Nearest driver is ${liveNearestKm.toStringAsFixed(1)} km away '
          '(straight-line Haversine distance; fleet avg ${avgKm.toStringAsFixed(1)} km).';
    } else if (onlineCount > 0) {
      infoText =
          '$onlineCount online broker${onlineCount == 1 ? '' : 's'} currently active with verified $vehLabel drivers and live GPS coordinates.';
    } else {
      infoText =
          'No online broker currently has an available $vehLabel driver with a fresh GPS heartbeat (≤ 120s).';
    }

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: isDark
            ? Appcolors.primaryBlue.withValues(alpha: 0.14)
            : const Color(0xFFEDF4FF),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: isDark
              ? Appcolors.primaryBlue.withValues(alpha: 0.35)
              : const Color(0xFFCBDEFC),
        ),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Icon(Icons.info_rounded, size: 19, color: brandBlue),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              infoText,
              style: TextStyle(
                fontSize: 12,
                height: 1.35,
                color: isDark
                    ? theme.colorScheme.onSurface
                    : const Color(0xFF284266),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildAiAnalyzingCard(
    BuildContext context, {
    String? statusMessage,
  }) {
    final theme = Theme.of(context);
    final bool isDark = theme.brightness == Brightness.dark;
    final Color brandBlue = isDark ? Appcolors.primaryBlue : _cobaltBlue;
    final String effectiveStatus =
        (statusMessage != null && statusMessage.trim().isNotEmpty)
            ? statusMessage.trim()
            : 'Matching vehicle availability & evaluating broker performance...';

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: theme.cardColor,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: brandBlue.withValues(alpha: isDark ? 0.45 : 0.25),
        ),
        boxShadow: [
          BoxShadow(
            color: brandBlue.withValues(alpha: isDark ? 0.14 : 0.06),
            blurRadius: 12,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: brandBlue.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(
                  Icons.auto_awesome_rounded,
                  size: 18,
                  color: brandBlue,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  'AI is analyzing your shipment requirements and finding the most suitable brokers for your request.',
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w700,
                    height: 1.35,
                    color: theme.colorScheme.onSurface,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          ClipRRect(
            borderRadius: BorderRadius.circular(6),
            child: LinearProgressIndicator(
              minHeight: 5,
              backgroundColor: brandBlue.withValues(alpha: 0.14),
              valueColor: AlwaysStoppedAnimation<Color>(brandBlue),
            ),
          ),
          const SizedBox(height: 10),
          Text(
            effectiveStatus,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w500,
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildLoadingSkeletonList(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _buildAiAnalyzingCard(
          context,
          statusMessage: 'Analyzing shipment requirements...',
        ),
        const SizedBox(height: 16),
        const ShimmerBox(
          width: double.infinity,
          height: 44,
          borderRadius: BorderRadius.all(Radius.circular(12)),
        ),
        const SizedBox(height: 14),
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
        borderRadius: BorderRadius.circular(14),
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

class _SegmentTabButton extends StatelessWidget {
  final bool selected;
  final Color activeColor;
  final IconData icon;
  final String label;
  final VoidCallback onTap;

  const _SegmentTabButton({
    super.key,
    required this.selected,
    required this.activeColor,
    required this.icon,
    required this.label,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final Color fgColor =
        selected ? Colors.white : theme.colorScheme.onSurfaceVariant;

    return GestureDetector(
      onTap: onTap,
      behavior: HitTestBehavior.opaque,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
        decoration: BoxDecoration(
          color: selected ? activeColor : Colors.transparent,
          borderRadius: BorderRadius.circular(9),
          boxShadow: selected
              ? [
                  BoxShadow(
                    color: activeColor.withValues(alpha: 0.22),
                    blurRadius: 6,
                    offset: const Offset(0, 2),
                  ),
                ]
              : null,
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icon, size: 17, color: fgColor),
            const SizedBox(width: 7),
            Flexible(
              child: Text(
                label,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  color: fgColor,
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _BrokerListCard extends StatelessWidget {
  final Map<String, dynamic> broker;
  final bool isOffline;
  final VoidCallback onTap;

  const _BrokerListCard({
    super.key,
    required this.broker,
    required this.isOffline,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final bool isDark = theme.brightness == Brightness.dark;

    final String name = (broker['companyName'] ??
            broker['company_name'] ??
            broker['name'] ??
            broker['broker_name'] ??
            'Broker')
        .toString();
    final String photoUrl = GetBrokerCubit.resolveBrokerPhotoUrl(broker);
    final double rating = (broker['rating'] as num?)?.toDouble() ?? 0.0;
    final int reviews = (broker['total_reviews'] as num?)?.toInt() ??
        (broker['review_count'] as num?)?.toInt() ??
        (broker['reviews'] as num?)?.toInt() ??
        0;
    final String location =
        (broker['brokerLocation'] as String?)?.trim().isNotEmpty == true
            ? (broker['brokerLocation'] as String).trim()
            : GetBrokerCubit.resolveBrokerLocation(broker);
    final int completedOrders =
        GetBrokerCubit.resolveCompletedOrdersCount(broker);
    final bool verified = GetBrokerCubit.isBrokerVerified(broker);
    final double? distKm =
        (broker['nearestDriverDistanceKm'] as num?)?.toDouble();
    final String? offlineStatusLabel = isOffline
        ? (broker['offlineStatusLabel']?.toString() ??
            (broker['hasMatchingOnRideDriver'] == true ? 'On Ride' : 'Offline'))
        : null;

    return Material(
      color: isOffline
          ? theme.cardColor.withValues(alpha: isDark ? 0.80 : 0.90)
          : theme.cardColor,
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(14),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: theme.dividerColor.withValues(alpha: isDark ? 0.32 : 0.65),
            ),
            boxShadow: isDark
                ? null
                : [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.03),
                      blurRadius: 8,
                      offset: const Offset(0, 2),
                    ),
                  ],
          ),
          child: BrokerMetricRow(
            name: name,
            photoUrl: photoUrl,
            rating: rating,
            totalReviews: reviews,
            location: location,
            completedOrdersCount: completedOrders,
            isVerified: verified,
            distanceKm: distKm,
            isOffline: isOffline,
            offlineStatusLabel: offlineStatusLabel,
          ),
        ),
      ),
    );
  }
}
