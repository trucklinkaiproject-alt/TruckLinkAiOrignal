import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:trucklinkai_orignal/Core/Constants/appColors.dart';
import 'package:trucklinkai_orignal/Features/User%20Module/Models/brokerRecommendationModel.dart';
import 'package:trucklinkai_orignal/Features/User%20Module/Pages/brokerDetailpage.dart';
import 'package:trucklinkai_orignal/Features/User%20Module/Widgets/aiRecommendationCard.dart';
import 'package:trucklinkai_orignal/Features/User%20Module/Widgets/appBar.dart';
import 'package:trucklinkai_orignal/Features/User%20Module/Widgets/brokerdetailcontainer.dart';
import 'package:trucklinkai_orignal/Features/User%20Module/bloc/CreateReqBloc/createReqcubit.dart';
import 'package:trucklinkai_orignal/Features/User%20Module/bloc/brokerRecommendationBloc/brokerRecommendationCubit.dart';
import 'package:trucklinkai_orignal/Features/User%20Module/bloc/brokerRecommendationBloc/brokerRecommendationState.dart';
import 'package:trucklinkai_orignal/Features/User%20Module/bloc/getBrokerBloc/getBrokerCubit.dart';
import 'package:trucklinkai_orignal/Features/User%20Module/bloc/getBrokerBloc/getBrokerState.dart';

class BrokerSelectionPage extends StatefulWidget {
  final String? requiredVehicleType;

  const BrokerSelectionPage({super.key, this.requiredVehicleType});

  @override
  State<BrokerSelectionPage> createState() => _BrokerSelectionPageState();
}

class _BrokerSelectionPageState extends State<BrokerSelectionPage> {
  String _effectiveVehicleType = '';
  String _lastEvaluatedBrokerSignature = '';
  bool _showOfflineBrokers = false;

  String _brokerUniqueId(Map<String, dynamic> broker) =>
      (broker['uid'] ?? broker['brokerId'] ?? broker['id'] ?? '').toString().trim();

  @override
  void initState() {
    super.initState();
    _effectiveVehicleType = widget.requiredVehicleType ??
        context.read<CreateReqCubit>().currentRequest?.vehicleType ??
        '';

    context.read<BrokerRecommendationCubit>().reset();

    final currentReq = context.read<CreateReqCubit>().currentRequest;

    if (_effectiveVehicleType.isNotEmpty) {
      context.read<GetBrokerCubit>().listenToEligibleBrokers(
            _effectiveVehicleType,
            pickupLat: currentReq?.pickupLat,
            pickupLng: currentReq?.pickupLng,
          );
    } else {
      context.read<GetBrokerCubit>().fetchAllBroker();
    }
  }

  /// Orchestrates Module 5:
  /// - If zero eligible brokers exist for the required vehicle type -> Skip AI inference completely.
  /// - If >= 1 eligible brokers exist -> Run AI recommender on those genuine candidates.
  void _evaluateAiRecommendations(List<Map<String, dynamic>> eligibleBrokers) {
    final ids = eligibleBrokers
        .map((b) => (b['uid'] ?? b['brokerId'] ?? b['id'] ?? '').toString())
        .toList()
      ..sort();
    final signature = "${_effectiveVehicleType}_${ids.join(',')}";
    if (signature == _lastEvaluatedBrokerSignature) return;
    _lastEvaluatedBrokerSignature = signature;

    final recCubit = context.read<BrokerRecommendationCubit>();
    if (eligibleBrokers.isEmpty) {
      recCubit.skipDueToNoEligibleBrokers(
        _effectiveVehicleType.isNotEmpty ? _effectiveVehicleType : 'selected vehicle',
      );
      return;
    }

    final currentReq = context.read<CreateReqCubit>().currentRequest;
    if (currentReq != null) {
      recCubit.fetchRecommendations(request: currentReq);
    }
  }

  void _retryAiRecommendations() {
    _lastEvaluatedBrokerSignature = '';
    final brokers = context.read<GetBrokerCubit>().brokers;
    _evaluateAiRecommendations(brokers);
  }

  void _selectBrokerFromAi(BrokerRecommendationModel rec) {
    final currentReq = context.read<CreateReqCubit>().currentRequest;
    if (currentReq != null) {
      currentReq.brokerId = rec.brokerId;
    }

    final allBrokers = context.read<GetBrokerCubit>().brokers;
    Map<String, dynamic> brokerData;
    final matchIndex = allBrokers.indexWhere(
      (b) => (b['uid'] ?? b['brokerId'] ?? b['id']) == rec.brokerId,
    );

    if (matchIndex != -1) {
      brokerData = allBrokers[matchIndex];
    } else {
      brokerData = {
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
    }

    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => BrokerDetailPage(brokerData: brokerData),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      backgroundColor: theme.scaffoldBackgroundColor,
      body: SafeArea(
        child: BlocListener<GetBrokerCubit, GetBrokerState>(
          listener: (context, brokerState) {
            if (brokerState is GetBrokerLoadedState) {
              final eligibleBrokers = context.read<GetBrokerCubit>().brokers;
              _evaluateAiRecommendations(eligibleBrokers);
            }
          },
          child: SingleChildScrollView(
            physics: const BouncingScrollPhysics(),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 14),
              color: theme.scaffoldBackgroundColor,
              child: Column(
                mainAxisAlignment: MainAxisAlignment.start,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  AppBarContainer(title: "Choose Broker", backArrow: true),
                  const SizedBox(height: 16),

                  // ── Vehicle Requirement Badge ─────────────────────────
                  if (_effectiveVehicleType.isNotEmpty)
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 10,
                      ),
                      margin: const EdgeInsets.only(bottom: 16),
                      decoration: BoxDecoration(
                        color: Appcolors.primaryBlue.withValues(alpha: 0.08),
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(
                          color: Appcolors.primaryBlue.withValues(alpha: 0.2),
                        ),
                      ),
                      child: Row(
                        children: [
                          Container(
                            padding: const EdgeInsets.all(6),
                            decoration: BoxDecoration(
                              color: Appcolors.primaryBlue.withValues(alpha: 0.15),
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: const Icon(
                              Icons.local_shipping_rounded,
                              size: 18,
                              color: Appcolors.primaryBlue,
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  "Filtering Online Brokers with:",
                                  style: TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w600,
                                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                                  ),
                                ),
                                Text(
                                  "$_effectiveVehicleType Drivers Available",
                                  style: const TextStyle(
                                    fontSize: 13.5,
                                    fontWeight: FontWeight.w800,
                                    color: Appcolors.primaryBlue,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 3,
                            ),
                            decoration: BoxDecoration(
                              color: Colors.green.withValues(alpha: 0.15),
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: const Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                CircleAvatar(
                                  radius: 3.5,
                                  backgroundColor: Colors.green,
                                ),
                                SizedBox(width: 5),
                                Text(
                                  "Online Only",
                                  style: TextStyle(
                                    color: Colors.green,
                                    fontSize: 10.5,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),

                  // ── AI Recommendation Section ──────────────────────────
                  BlocBuilder<BrokerRecommendationCubit, BrokerRecommendationState>(
                    builder: (context, aiState) {
                      if (aiState is BrokerRecommendationLoadingState) {
                        return Container(
                          width: double.infinity,
                          margin: const EdgeInsets.only(bottom: 20),
                          padding: const EdgeInsets.all(18),
                          decoration: BoxDecoration(
                            color: Colors.white,
                            borderRadius: BorderRadius.circular(18),
                            border: Border.all(
                              color: Appcolors.primaryBlue.withValues(alpha: 0.2),
                            ),
                          ),
                          child: Row(
                            children: [
                              const SizedBox(
                                width: 22,
                                height: 22,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2.2,
                                  color: Appcolors.primaryBlue,
                                ),
                              ),
                              const SizedBox(width: 14),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      "AI Recommender Running...",
                                      style: TextStyle(
                                        fontSize: 13,
                                        fontWeight: FontWeight.w700,
                                        color: Theme.of(context).colorScheme.onSurface,
                                      ),
                                    ),
                                    SizedBox(height: 2),
                                    Text(
                                      aiState.message,
                                      style: TextStyle(
                                        fontSize: 11,
                                        color: Theme.of(context).colorScheme.onSurfaceVariant,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        );
                      }

                      if (aiState is BrokerRecommendationLoadedState &&
                          aiState.recommendations.isNotEmpty) {
                        return Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Container(
                                  padding: const EdgeInsets.all(5),
                                  decoration: BoxDecoration(
                                    color: Appcolors.primaryBlue.withValues(alpha: 0.12),
                                    borderRadius: BorderRadius.circular(8),
                                  ),
                                  child: const Icon(
                                    Icons.auto_awesome,
                                    color: Appcolors.primaryBlue,
                                    size: 16,
                                  ),
                                ),
                                SizedBox(width: 8),
                                Text(
                                  "Top AI Broker Matches",
                                  style: TextStyle(
                                    fontSize: 15.5,
                                    fontWeight: FontWeight.w800,
                                    color: Theme.of(context).colorScheme.onSurface,
                                  ),
                                ),
                                const Spacer(),
                                Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                                  decoration: BoxDecoration(
                                    color: Appcolors.primaryBlue.withValues(alpha: 0.1),
                                    borderRadius: BorderRadius.circular(10),
                                  ),
                                  child: Text(
                                    aiState.recommendations.length == 1
                                        ? "1 Eligible Match"
                                        : "Top ${aiState.recommendations.length} Ranked",
                                    style: const TextStyle(
                                      color: Appcolors.primaryBlue,
                                      fontSize: 11,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 12),
                            ...aiState.recommendations.map((rec) {
                              return AiRecommendationCard(
                                recommendation: rec,
                                onTap: () => _selectBrokerFromAi(rec),
                              );
                            }),
                            const SizedBox(height: 14),
                          ],
                        );
                      }

                      if (aiState is BrokerRecommendationEmptyState) {
                        // Scenario A / No eligible GPS-verified recommendations
                        return Container(
                          width: double.infinity,
                          margin: const EdgeInsets.only(bottom: 18),
                          padding: const EdgeInsets.all(16),
                          decoration: BoxDecoration(
                            color: Colors.orange.withValues(alpha: 0.08),
                            borderRadius: BorderRadius.circular(16),
                            border: Border.all(
                              color: Colors.orange.withValues(alpha: 0.3),
                            ),
                          ),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Icon(
                                Icons.info_outline_rounded,
                                color: Colors.orange,
                                size: 22,
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      "No suitable broker available for the selected vehicle type.",
                                      style: TextStyle(
                                        fontSize: 13.5,
                                        fontWeight: FontWeight.w800,
                                        color: Theme.of(context).colorScheme.onSurface,
                                      ),
                                    ),
                                    const SizedBox(height: 4),
                                    Text(
                                      aiState.message,
                                      style: TextStyle(
                                        fontSize: 12,
                                        color: Colors.grey[700],
                                        height: 1.35,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        );
                      }

                      if (aiState is BrokerRecommendationErrorState) {
                        return Container(
                          margin: const EdgeInsets.only(bottom: 18),
                          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                          decoration: BoxDecoration(
                            color: Colors.amber.withValues(alpha: 0.12),
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(color: Colors.amber.withValues(alpha: 0.3)),
                          ),
                          child: Row(
                            children: [
                              Icon(Icons.info_outline, color: Colors.orange, size: 18),
                              SizedBox(width: 10),
                              Expanded(
                                child: Text(
                                  aiState.error,
                                  style: TextStyle(fontSize: 11.5, color: Theme.of(context).colorScheme.onSurface),
                                ),
                              ),
                              if (aiState.canRetry) ...[
                                const SizedBox(width: 8),
                                InkWell(
                                  onTap: _retryAiRecommendations,
                                  borderRadius: BorderRadius.circular(8),
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                                    decoration: BoxDecoration(
                                      color: Appcolors.primaryBlue,
                                      borderRadius: BorderRadius.circular(8),
                                    ),
                                    child: const Text(
                                      "Retry AI",
                                      style: TextStyle(
                                        color: Colors.white,
                                        fontSize: 11,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                  ),
                                ),
                              ],
                            ],
                          ),
                        );
                      }

                      return SizedBox.shrink();
                    },
                  ),

                  Text(
                    "Eligible Brokers",
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.onSurface,
                      fontSize: 15,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 10),

                  // ── Real-Time Filtered Brokers Stream/State ─────────────
                  BlocBuilder<GetBrokerCubit, GetBrokerState>(
                    builder: (context, state) {
                      if (state is GetBrokerLoadingState) {
                        return const Padding(
                          padding: EdgeInsets.symmetric(vertical: 40),
                          child: Center(
                            child: CircularProgressIndicator(
                              color: Appcolors.primaryBlue,
                            ),
                          ),
                        );
                      }

                      if (state is GetBrokerErrorState) {
                        return Center(
                          child: Padding(
                            padding: const EdgeInsets.all(24.0),
                            child: Text(
                              "Error: ${state.error}",
                              style: const TextStyle(color: Colors.red, fontSize: 13),
                            ),
                          ),
                        );
                      }

                      final cubit = context.read<GetBrokerCubit>();
                      final rawOnlineBrokers = state is GetBrokerLoadedState
                          ? state.brokers
                          : cubit.brokers;
                      final rawOfflineBrokers = state is GetBrokerLoadedState
                          ? state.offlineBrokers
                          : cubit.offlineBrokers;

                      final aiState = context.watch<BrokerRecommendationCubit>().state;
                      final Set<String> aiRecommendedIds =
                          aiState is BrokerRecommendationLoadedState
                              ? aiState.recommendations
                                  .map((r) => r.brokerId.trim())
                                  .where((id) => id.isNotEmpty)
                                  .toSet()
                              : {};

                      final Set<String> seenIds = {...aiRecommendedIds};
                      final List<Map<String, dynamic>> onlineBrokers = [];
                      for (final b in rawOnlineBrokers) {
                        final id = _brokerUniqueId(b);
                        if (id.isEmpty || seenIds.contains(id)) continue;
                        seenIds.add(id);
                        onlineBrokers.add(b);
                      }

                      final List<Map<String, dynamic>> offlineBrokers = [];
                      for (final b in rawOfflineBrokers) {
                        final id = _brokerUniqueId(b);
                        if (id.isEmpty || seenIds.contains(id)) continue;
                        seenIds.add(id);
                        offlineBrokers.add(b);
                      }

                      if (onlineBrokers.isEmpty &&
                          offlineBrokers.isEmpty &&
                          aiRecommendedIds.isEmpty) {
                        return Container(
                          width: double.infinity,
                          margin: const EdgeInsets.symmetric(vertical: 20),
                          padding: const EdgeInsets.all(28),
                          decoration: BoxDecoration(
                            color: Theme.of(context).cardColor,
                            borderRadius: BorderRadius.circular(20),
                            boxShadow: [
                              BoxShadow(
                                color: Colors.black.withValues(alpha: 0.03),
                                blurRadius: 10,
                                offset: const Offset(0, 3),
                              ),
                            ],
                          ),
                          child: Column(
                            children: [
                              Container(
                                width: 64,
                                height: 64,
                                decoration: BoxDecoration(
                                  color: Colors.orange.withValues(alpha: 0.12),
                                  shape: BoxShape.circle,
                                ),
                                child: const Icon(
                                  Icons.no_accounts_outlined,
                                  color: Colors.orange,
                                  size: 32,
                                ),
                              ),
                              const SizedBox(height: 16),
                              Text(
                                "No suitable broker available for the selected vehicle type.",
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                  fontSize: 15.5,
                                  fontWeight: FontWeight.w800,
                                  color: Theme.of(context).colorScheme.onSurface,
                                ),
                              ),
                              const SizedBox(height: 8),
                              Text(
                                _effectiveVehicleType.isNotEmpty
                                    ? "Currently, no broker has a driver for '$_effectiveVehicleType'. Please try another vehicle type or check again later."
                                    : "No active brokers are available at this moment.",
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                  fontSize: 13,
                                  color: Colors.grey[600],
                                  height: 1.4,
                                ),
                              ),
                            ],
                          ),
                        );
                      }

                      Widget buildBrokerCard(
                        Map<String, dynamic> broker, {
                        required bool isOnlineSection,
                      }) {
                        final int onlineMatchingCount =
                            (broker['onlineMatchingDriverCount'] as num?)?.toInt() ?? 0;
                        final int totalDrivers =
                            (broker['totalDriverCount'] as num?)?.toInt() ?? 0;
                        final int onlineDrivers =
                            (broker['onlineDriverCount'] as num?)?.toInt() ?? 0;
                        final int offlineDrivers =
                            (broker['offlineDriverCount'] as num?)?.toInt() ?? 0;
                        final int availableDrivers =
                            (broker['availableDriverCount'] as num?)?.toInt() ?? 0;
                        final int onRideDrivers =
                            (broker['onRideDriverCount'] as num?)?.toInt() ?? 0;
                        final bool brokerPresenceOnline =
                            broker['broker_presence_online'] == true;
                        final List<String> vehicleTypes =
                            (broker['driverVehicleTypes'] as List?)
                                    ?.map((e) => e.toString())
                                    .toList() ??
                                const [];

                        final String availabilityNote = isOnlineSection
                            ? "Online • $onlineMatchingCount eligible driver${onlineMatchingCount == 1 ? '' : 's'} ready"
                            : (brokerPresenceOnline
                                ? "Broker Online • Not eligible for immediate assignment"
                                : "Broker Offline • Not available for immediate assignment");

                        return Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Padding(
                              padding: const EdgeInsets.only(left: 22, right: 22, bottom: 4),
                              child: Row(
                                children: [
                                  Container(
                                    width: 8,
                                    height: 8,
                                    decoration: BoxDecoration(
                                      color: isOnlineSection
                                          ? Colors.green
                                          : (brokerPresenceOnline ? Colors.orange : Colors.grey),
                                      shape: BoxShape.circle,
                                    ),
                                  ),
                                  const SizedBox(width: 6),
                                  Expanded(
                                    child: Text(
                                      availabilityNote,
                                      style: TextStyle(
                                        fontSize: 11.5,
                                        fontWeight: FontWeight.w700,
                                        color: isOnlineSection
                                            ? Colors.green.shade700
                                            : (brokerPresenceOnline
                                                ? Colors.orange.shade700
                                                : Colors.grey.shade600),
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            if (!isOnlineSection)
                              Padding(
                                padding: const EdgeInsets.only(left: 22, right: 22, bottom: 6),
                                child: Wrap(
                                  spacing: 8,
                                  runSpacing: 4,
                                  children: [
                                    Text(
                                      "Drivers: $totalDrivers total",
                                      style: TextStyle(fontSize: 11, color: Colors.grey[600], fontWeight: FontWeight.w600),
                                    ),
                                    Text(
                                      "• Online: $onlineDrivers",
                                      style: TextStyle(fontSize: 11, color: Colors.grey[600]),
                                    ),
                                    Text(
                                      "• Offline: $offlineDrivers",
                                      style: TextStyle(fontSize: 11, color: Colors.grey[600]),
                                    ),
                                    Text(
                                      "• Available: $availableDrivers",
                                      style: TextStyle(fontSize: 11, color: Colors.grey[600]),
                                    ),
                                    Text(
                                      "• On Ride: $onRideDrivers",
                                      style: TextStyle(fontSize: 11, color: Colors.grey[600]),
                                    ),
                                    if (vehicleTypes.isNotEmpty)
                                      Text(
                                        "• Vehicles: ${vehicleTypes.join(', ')}",
                                        style: TextStyle(fontSize: 11, color: Colors.grey[600]),
                                      ),
                                  ],
                                ),
                              ),
                            Brokerdetailcontainer(
                              name: broker["companyName"] ??
                                  broker["name"] ??
                                  broker["broker_name"] ??
                                  "Broker",
                              location: broker["location"] ??
                                  broker["address"] ??
                                  broker["city"] ??
                                  "Location not specified",
                              rating: broker["rating"]?.toString() ?? "0.0",
                              reviews: broker["reviews"]?.toString() ??
                                  broker["total_reviews"]?.toString() ??
                                  "0",
                              showDriverDistance: true,
                              nearestDistanceKm: isOnlineSection
                                  ? (broker["nearestDriverDistanceKm"] as num?)
                                      ?.toDouble()
                                  : (broker["nearestOfflineDriverDistanceKm"] as num?)
                                      ?.toDouble(),
                              brokerUid:
                                  broker["uid"] ?? broker["brokerId"] ?? broker["id"],
                              ontap: () {
                                Navigator.push(
                                  context,
                                  MaterialPageRoute(
                                    builder: (_) => BrokerDetailPage(
                                      brokerData: broker,
                                    ),
                                  ),
                                );
                              },
                            ),
                          ],
                        );
                      }

                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              const Icon(Icons.circle, color: Colors.green, size: 10),
                              const SizedBox(width: 6),
                              Text(
                                aiRecommendedIds.isNotEmpty
                                    ? "Remaining Online Brokers (${onlineBrokers.length})"
                                    : "Online Eligible Brokers (${onlineBrokers.length})",
                                style: TextStyle(
                                  color: Theme.of(context).colorScheme.onSurface,
                                  fontSize: 13.5,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 8),
                          if (onlineBrokers.isEmpty)
                            Padding(
                              padding: const EdgeInsets.only(bottom: 14),
                              child: Text(
                                aiRecommendedIds.isNotEmpty
                                    ? "All currently online eligible brokers are shown in AI Recommendations above."
                                    : "No eligible brokers are currently online with an active driver for this vehicle type.",
                                style: TextStyle(
                                  fontSize: 12.5,
                                  color: Colors.grey[600],
                                ),
                              ),
                            )
                          else
                            ListView.builder(
                              shrinkWrap: true,
                              physics: const NeverScrollableScrollPhysics(),
                              itemCount: onlineBrokers.length,
                              itemBuilder: (context, index) => buildBrokerCard(
                                onlineBrokers[index],
                                isOnlineSection: true,
                              ),
                            ),

                          const SizedBox(height: 16),

                          // ── Show / Hide Offline Brokers Toggle ──────────────────
                          SizedBox(
                            width: double.infinity,
                            child: OutlinedButton.icon(
                              onPressed: () {
                                setState(() {
                                  _showOfflineBrokers = !_showOfflineBrokers;
                                });
                              },
                              icon: Icon(
                                _showOfflineBrokers
                                    ? Icons.visibility_off_outlined
                                    : Icons.visibility_outlined,
                                size: 18,
                                color: Appcolors.primaryBlue,
                              ),
                              label: Text(
                                _showOfflineBrokers
                                    ? "Hide Offline Brokers"
                                    : "Show Offline Brokers",
                                style: const TextStyle(
                                  color: Appcolors.primaryBlue,
                                  fontSize: 13.5,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              style: OutlinedButton.styleFrom(
                                side: BorderSide(
                                  color: Appcolors.primaryBlue.withValues(alpha: 0.35),
                                ),
                                padding: const EdgeInsets.symmetric(vertical: 12),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(14),
                                ),
                              ),
                            ),
                          ),

                          if (_showOfflineBrokers) ...[
                            const SizedBox(height: 14),
                            Row(
                              children: [
                                Icon(Icons.circle, color: Colors.grey[500], size: 10),
                                const SizedBox(width: 6),
                                Text(
                                  "Offline Eligible Brokers (${offlineBrokers.length})",
                                  style: TextStyle(
                                    color: Theme.of(context).colorScheme.onSurface,
                                    fontSize: 13.5,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 8),
                            if (offlineBrokers.isEmpty)
                              Padding(
                                padding: const EdgeInsets.only(bottom: 14),
                                child: Text(
                                  "No additional offline brokers match this vehicle type.",
                                  style: TextStyle(
                                    fontSize: 12.5,
                                    color: Colors.grey[600],
                                  ),
                                ),
                              )
                            else
                              ListView.builder(
                                shrinkWrap: true,
                                physics: const NeverScrollableScrollPhysics(),
                                itemCount: offlineBrokers.length,
                                itemBuilder: (context, index) => buildBrokerCard(
                                  offlineBrokers[index],
                                  isOnlineSection: false,
                                ),
                              ),
                          ],
                        ],
                      );
                    },
                  ),

                  const SizedBox(height: 30),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
