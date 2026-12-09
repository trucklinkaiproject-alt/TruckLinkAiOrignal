import 'dart:async';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:trucklinkai_orignal/Core/Widgets/appSkeleton.dart';
import 'package:trucklinkai_orignal/Core/Constants/appColors.dart';
import 'package:trucklinkai_orignal/Features/User Module/Pages/brokerDetailpage.dart';

class BrokerListPage extends StatefulWidget {
  final String? requiredVehicleType;
  const BrokerListPage({super.key, this.requiredVehicleType});

  @override
  State<BrokerListPage> createState() => _BrokerListPageState();
}

class _BrokerListPageState extends State<BrokerListPage> {
  final TextEditingController _searchController = TextEditingController();
  late final Stream<QuerySnapshot> _brokersStream;
  StreamSubscription<QuerySnapshot>? _completedOrdersSub;
  final ValueNotifier<Map<String, int>> _completedCountsNotifier =
      ValueNotifier<Map<String, int>>({});

  @override
  void initState() {
    super.initState();
    _brokersStream = FirebaseFirestore.instance.collection("Broker").snapshots();
    _completedOrdersSub = FirebaseFirestore.instance
        .collection("Orders")
        .where("status", whereIn: const ["completed", "delivered"])
        .snapshots()
        .listen((snapshot) {
      final Map<String, int> nextCounts = {};
      final Set<String> seenOrderIds = {};
      for (final doc in snapshot.docs) {
        if (!seenOrderIds.add(doc.id)) continue;
        final data = doc.data();
        final String bId =
            (data['broker_id'] ?? data['brokerId'] ?? '').toString().trim();
        if (bId.isNotEmpty) {
          nextCounts[bId] = (nextCounts[bId] ?? 0) + 1;
        }
      }
      if (!mapEquals(_completedCountsNotifier.value, nextCounts)) {
        _completedCountsNotifier.value = nextCounts;
      }
    }, onError: (_) {});
  }

  List<Map<String, dynamic>> _filterBrokers(List<Map<String, dynamic>> rawBrokers) {
    final query = _searchController.text.trim().toLowerCase();

    final list = rawBrokers.where((b) {
      final status = (b['status'] ?? 'active').toString().toLowerCase();
      if (status == 'blocked' || status == 'suspended' || status == 'deleted') {
        return false;
      }
      final name = (b['name'] ?? b['broker_name'] ?? '').toString().toLowerCase();
      final location = (b['location'] ?? b['address'] ?? b['city'] ?? '').toString().toLowerCase();
      return query.isEmpty || name.contains(query) || location.contains(query);
    }).toList();

    // Sort verified & higher-rated genuine brokers naturally
    list.sort((a, b) {
      final ratingA = (a['rating'] as num?)?.toDouble() ?? 0.0;
      final ratingB = (b['rating'] as num?)?.toDouble() ?? 0.0;
      return ratingB.compareTo(ratingA);
    });

    return list;
  }

  @override
  void dispose() {
    _completedOrdersSub?.cancel();
    _completedCountsNotifier.dispose();
    _searchController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final onSurface = theme.colorScheme.onSurface;
    final muted = theme.colorScheme.onSurfaceVariant;
    return Scaffold(
      backgroundColor: theme.scaffoldBackgroundColor,
      body: SafeArea(
        child: StreamBuilder<QuerySnapshot>(
          stream: _brokersStream,
          builder: (context, snapshot) {
            if (snapshot.connectionState == ConnectionState.waiting && !snapshot.hasData) {
              return const BrokerListPageSkeleton();
            }

            final docs = snapshot.data?.docs ?? [];
            final List<Map<String, dynamic>> rawBrokers = docs.map((doc) {
              return {
                'id': doc.id,
                'brokerId': doc.id,
                'uid': doc.id,
                ...doc.data() as Map<String, dynamic>,
              };
            }).toList();

            final filteredBrokers = _filterBrokers(rawBrokers);

            return LayoutBuilder(
              builder: (context, constraints) {
                final width = constraints.maxWidth;
                final bool isMobile = width < 600;
                final double horizontalPadding = isMobile ? 22 : width * 0.12;

                return Column(
                  children: [
                    // -------- Header --------
                    Padding(
                      padding: EdgeInsets.fromLTRB(
                        horizontalPadding,
                        15,
                        horizontalPadding,
                        16,
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              _BackButton(onTap: () => Navigator.pop(context)),
                              const SizedBox(width: 14),
                              Expanded(
                                child: Text(
                                  "All Brokers",
                                  style: TextStyle(
                                    fontSize: 20,
                                    fontWeight: FontWeight.w800,
                                    color: onSurface,
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 4),
                          Text(
                            "${filteredBrokers.length} verified & available brokers",
                            style: TextStyle(
                              fontSize: 13,
                              color: muted,
                            ),
                          ),
                        ],
                      ),
                    ),

                    // -------- Search --------
                    Padding(
                      padding: EdgeInsets.symmetric(
                        horizontal: horizontalPadding,
                      ),
                      child: _SearchField(
                        controller: _searchController,
                        onChanged: (_) => setState(() {}),
                      ),
                    ),

                    const SizedBox(height: 12),

                    // -------- Real-Time Broker list --------
                    Expanded(
                      child: filteredBrokers.isEmpty
                          ? const _EmptyState()
                          : ListView.separated(
                              padding: EdgeInsets.fromLTRB(
                                horizontalPadding,
                                8,
                                horizontalPadding,
                                24,
                              ),
                              itemCount: filteredBrokers.length,
                              separatorBuilder: (_, _) => const SizedBox(height: 12),
                              itemBuilder: (context, index) {
                                final brokerData = filteredBrokers[index];
                                return _BrokerCard(
                                  key: ValueKey('all_broker_${brokerData['id']}'),
                                  brokerData: brokerData,
                                  completedCountsListenable: _completedCountsNotifier,
                                  onTap: () {
                                    Navigator.push(
                                      context,
                                      MaterialPageRoute(
                                        builder: (_) => BrokerDetailPage(brokerData: brokerData),
                                      ),
                                    );
                                  },
                                );
                              },
                            ),
                    ),
                  ],
                );
              },
            );
          },
        ),
      ),
    );
  }
}

class _BackButton extends StatelessWidget {
  final VoidCallback onTap;
  const _BackButton({required this.onTap});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return InkWell(
      borderRadius: BorderRadius.circular(14),
      onTap: onTap,
      child: Container(
        width: 42,
        height: 42,
        decoration: BoxDecoration(
          color: theme.cardColor,
          borderRadius: BorderRadius.circular(14),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.06),
              blurRadius: 8,
              offset: const Offset(0, 2),
            ),
          ],
        ),
        child: Icon(Icons.arrow_back, color: theme.colorScheme.onSurface, size: 20),
      ),
    );
  }
}

class _SearchField extends StatelessWidget {
  final TextEditingController controller;
  final ValueChanged<String> onChanged;

  const _SearchField({required this.controller, required this.onChanged});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return TextField(
      controller: controller,
      onChanged: onChanged,
      style: TextStyle(fontSize: 14.5, color: theme.colorScheme.onSurface),
      decoration: InputDecoration(
        hintText: "Search by broker name or location",
        hintStyle: TextStyle(color: theme.colorScheme.onSurfaceVariant, fontSize: 14),
        prefixIcon: Icon(Icons.search, color: theme.colorScheme.onSurfaceVariant, size: 22),
        suffixIcon: controller.text.isEmpty
            ? null
            : IconButton(
                icon: Icon(Icons.close, color: theme.colorScheme.onSurfaceVariant, size: 18),
                onPressed: () {
                  controller.clear();
                  onChanged("");
                },
              ),
        filled: true,
        fillColor: theme.cardColor,
        contentPadding: const EdgeInsets.symmetric(vertical: 14),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: BorderSide.none,
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: BorderSide(color: theme.dividerColor.withValues(alpha: 0.4)),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: const BorderSide(color: Appcolors.primaryBlue, width: 1.6),
        ),
      ),
    );
  }
}

class _BrokerCard extends StatelessWidget {
  final Map<String, dynamic> brokerData;
  final ValueListenable<Map<String, int>> completedCountsListenable;
  final VoidCallback onTap;

  const _BrokerCard({
    super.key,
    required this.brokerData,
    required this.completedCountsListenable,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final onSurface = theme.colorScheme.onSurface;
    final muted = theme.colorScheme.onSurfaceVariant;
    final String name = (brokerData['name'] ?? brokerData['broker_name'] ?? 'Broker').toString();
    final String location = (brokerData['location'] ?? brokerData['address'] ?? brokerData['city'] ?? 'Location not specified').toString();
    final String brokerId = (brokerData['brokerId'] ?? brokerData['id'] ?? '').toString();
    final double rating = (brokerData['rating'] as num?)?.toDouble() ?? 0.0;
    final int completedOrders = [
      (brokerData['completed_requests'] as num?)?.toInt() ?? 0,
      (brokerData['total_orders_completed'] as num?)?.toInt() ?? 0,
      (brokerData['completed_orders'] as num?)?.toInt() ?? 0,
      (brokerData['completedOrders'] as num?)?.toInt() ?? 0,
    ].reduce((a, b) => a > b ? a : b);
    final bool isVerified = brokerData['isVerified'] == true || brokerData['is_verified'] == true;
    final String photoUrl = (brokerData['profile_image_url'] ??
            brokerData['profileImage'] ??
            brokerData['photoUrl'] ??
            '')
        .toString()
        .trim();

    final initials = name
        .trim()
        .split(RegExp(r"\s+"))
        .map((e) => e.isNotEmpty ? e[0] : "")
        .take(2)
        .join()
        .toUpperCase();

    return InkWell(
      borderRadius: BorderRadius.circular(18),
      onTap: onTap,
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: theme.cardColor,
          borderRadius: BorderRadius.circular(18),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.04),
              blurRadius: 10,
              offset: const Offset(0, 3),
            ),
          ],
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              width: 52,
              height: 52,
              decoration: BoxDecoration(
                color: Appcolors.primaryBlue.withValues(alpha: 0.1),
                shape: BoxShape.circle,
                image: photoUrl.isNotEmpty
                    ? DecorationImage(image: NetworkImage(photoUrl), fit: BoxFit.cover)
                    : null,
              ),
              alignment: Alignment.center,
              child: photoUrl.isEmpty
                  ? Text(
                      initials.isNotEmpty ? initials : "B",
                      style: const TextStyle(
                        color: Appcolors.primaryBlue,
                        fontWeight: FontWeight.w800,
                        fontSize: 16,
                      ),
                    )
                  : null,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          name,
                          overflow: TextOverflow.ellipsis,
                          maxLines: 1,
                          style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w800,
                            color: onSurface,
                          ),
                        ),
                      ),
                      if (isVerified) ...[
                        const SizedBox(width: 6),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                          decoration: BoxDecoration(
                            color: Appcolors.primaryBlue.withValues(alpha: 0.12),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: const Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(Icons.verified_rounded, size: 13, color: Appcolors.primaryBlue),
                              SizedBox(width: 3),
                              Text(
                                'Verified',
                                style: TextStyle(
                                  fontSize: 10,
                                  fontWeight: FontWeight.w700,
                                  color: Appcolors.primaryBlue,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ],
                  ),
                  const SizedBox(height: 2),
                  Text(
                    "Broker ID: $brokerId",
                    style: TextStyle(
                      fontSize: 11.5,
                      color: muted,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Row(
                    children: [
                      Icon(
                        Icons.location_on_outlined,
                        size: 13,
                        color: muted,
                      ),
                      const SizedBox(width: 3),
                      Expanded(
                        child: Text(
                          location,
                          overflow: TextOverflow.ellipsis,
                          maxLines: 1,
                          style: TextStyle(
                            fontSize: 12.5,
                            color: muted,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Icon(
                        Icons.star_rounded,
                        size: 16,
                        color: Colors.amber[600],
                      ),
                      const SizedBox(width: 3),
                      Text(
                        rating > 0 ? rating.toStringAsFixed(1) : 'New',
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w700,
                          color: onSurface,
                        ),
                      ),
                      const SizedBox(width: 14),
                      Icon(
                        Icons.check_circle_outline_rounded,
                        size: 14,
                        color: Appcolors.tertiaryGreen,
                      ),
                      const SizedBox(width: 4),
                      ValueListenableBuilder<Map<String, int>>(
                        valueListenable: completedCountsListenable,
                        builder: (context, liveCounts, _) {
                          final int liveCount = liveCounts[brokerId] ?? 0;
                          final int displayCount = liveCount > completedOrders
                              ? liveCount
                              : completedOrders;
                          return Text(
                            "$displayCount completed orders",
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: muted,
                            ),
                          );
                        },
                      ),
                    ],
                  ),
                ],
              ),
            ),
            Icon(Icons.chevron_right, color: muted),
          ],
        ),
      ),
    );
  }
}

class _EmptyState extends StatelessWidget {
  const _EmptyState();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 84,
              height: 84,
              decoration: BoxDecoration(
                color: Appcolors.primaryBlue.withValues(alpha: 0.1),
                shape: BoxShape.circle,
              ),
              child: const Icon(
                Icons.search_off_rounded,
                size: 38,
                color: Appcolors.primaryBlue,
              ),
            ),
            const SizedBox(height: 18),
            Text(
              "No brokers found",
              style: TextStyle(
                fontSize: 17,
                fontWeight: FontWeight.w800,
                color: theme.colorScheme.onSurface,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              "No active brokers match your search criteria. Check back soon!",
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 13.5,
                color: theme.colorScheme.onSurfaceVariant,
                height: 1.4,
              ),
            ),
          ],
        ),
      ),
    );
  }
}