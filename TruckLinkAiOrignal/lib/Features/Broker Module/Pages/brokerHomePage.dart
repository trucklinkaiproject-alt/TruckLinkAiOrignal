import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:trucklinkai_orignal/Core/Constants/app_text_styles.dart';
import 'package:trucklinkai_orignal/Core/Theme/hciTokens.dart';
import 'package:trucklinkai_orignal/Core/Widgets/appSkeleton.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:trucklinkai_orignal/Core/Services/brokerStatsService.dart';
import 'package:trucklinkai_orignal/Core/Widgets/hciComponents.dart';
import 'package:trucklinkai_orignal/Features/Broker%20Module/Pages/brokerAlertPage.dart';
import 'package:trucklinkai_orignal/Features/Broker%20Module/Pages/brokerFleetLiveMapPage.dart';
import 'package:trucklinkai_orignal/Features/Broker%20Module/Pages/brokerOrderPage.dart';
import 'package:trucklinkai_orignal/Features/Broker%20Module/Pages/orderDetailPage.dart';
import 'package:trucklinkai_orignal/Features/Broker%20Module/bloc/brokerBloc/brokerCubit.dart';
import 'package:trucklinkai_orignal/Features/Broker%20Module/bloc/brokerBloc/brokerStates.dart';
import 'package:trucklinkai_orignal/Features/Broker%20Module/bloc/brokerDriverNetworkBloc/brokerDriverNetworkCubit.dart';
import 'package:trucklinkai_orignal/Features/Broker%20Module/bloc/brokerDriverNetworkBloc/brokerDriverNetworkState.dart';
import 'package:trucklinkai_orignal/Features/Broker%20Module/utils/brokerDateFormatter.dart';
import 'package:trucklinkai_orignal/Features/Broker%20Module/utils/brokerOrderStatus.dart';
import 'package:trucklinkai_orignal/Features/Broker%20Module/widgets/brokerincomingreqcontainer.dart';

class BrokerHomePage extends StatefulWidget {
  const BrokerHomePage({super.key});

  @override
  State<BrokerHomePage> createState() => _BrokerHomePageState();
}

class _BrokerHomePageState extends State<BrokerHomePage> {
  Stream<QuerySnapshot>? _notifStream;
  Stream<DocumentSnapshot>? _brokerDocStream;
  Stream<QuerySnapshot>? _incomingRequestsStream;
  bool _didSyncBrokerStats = false;

  @override
  void initState() {
    super.initState();

    final String currentBrokerId =
        FirebaseAuth.instance.currentUser?.uid ?? '';
    if (currentBrokerId.isNotEmpty) {
      _notifStream = FirebaseFirestore.instance
          .collection("Broker")
          .doc(currentBrokerId)
          .collection("Notifications")
          .where("is_read", isEqualTo: false)
          .limit(20)
          .snapshots();
      _brokerDocStream = FirebaseFirestore.instance
          .collection("Broker")
          .doc(currentBrokerId)
          .snapshots();
      _incomingRequestsStream = FirebaseFirestore.instance
          .collection("Broker")
          .doc(currentBrokerId)
          .collection("IncomingRequests")
          .snapshots();
    }

    WidgetsBinding.instance.addPostFrameCallback((_) {
      context.read<BrokerCubit>().fetchUserData();
      context.read<BrokerCubit>().fetchIncomingReq();
      context.read<BrokerDriverNetworkCubit>().fetchNetworkDrivers();
    });
  }

  @override
  Widget build(BuildContext context) {
    final p = HciModulePalette.of(context);
    final String currentBrokerId =
        FirebaseAuth.instance.currentUser?.uid ?? '';

    return Scaffold(
      appBar: PreferredSize(
        preferredSize: const Size.fromHeight(kToolbarHeight),
        child: BlocBuilder<BrokerCubit, BrokerState>(
          builder: (context, brokerState) {
            final titleName = brokerState is BrokerLoadedState &&
                    (brokerState.userData ?? '').trim().isNotEmpty
                ? brokerState.userData!.trim()
                : 'Broker Hub';
            return HciAppBar(
              title: titleName,
              showBack: false,
              actions: [
                StreamBuilder<QuerySnapshot>(
                  stream: _notifStream ?? const Stream.empty(),
                  builder: (context, notifSnap) {
                    final unreadCount = notifSnap.data?.docs.length ?? 0;
                    return Padding(
                      padding: const EdgeInsets.only(right: 6),
                      child: HciHeaderPill(
                        onTap: () => Navigator.push(
                          context,
                          MaterialPageRoute(
                              builder: (_) => const BrokerAlertPage()),
                        ),
                        child: Stack(
                          clipBehavior: Clip.none,
                          children: [
                            const Icon(
                              Icons.notifications_none_rounded,
                              color: Colors.white,
                              size: 18,
                            ),
                            if (unreadCount > 0)
                              Positioned(
                                top: -3,
                                right: -4,
                                child: Container(
                                  width: 8,
                                  height: 8,
                                  decoration: const BoxDecoration(
                                    color: HciBrand.coral,
                                    shape: BoxShape.circle,
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
                StreamBuilder<DocumentSnapshot>(
                  stream: _brokerDocStream ?? const Stream.empty(),
                  builder: (context, bSnap) {
                    final bData =
                        bSnap.data?.data() as Map<String, dynamic>? ?? {};
                    final String currentStatus =
                        (bData['availability_status'] ??
                                bData['status'] ??
                                'online')
                            .toString()
                            .toLowerCase();
                    final bool isOnline = currentStatus != 'offline';

                    return InkWell(
                      borderRadius: BorderRadius.circular(20),
                      onTap: () async {
                        final newStatus = isOnline ? 'offline' : 'online';
                        await context
                            .read<BrokerCubit>()
                            .updateBrokerAvailability(newStatus);
                        if (context.mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(
                              content: Text(
                                newStatus == 'online'
                                    ? 'You are now Online & Active ✓'
                                    : 'You are now Offline',
                              ),
                              backgroundColor: newStatus == 'online'
                                  ? HciBrand.mint
                                  : Colors.grey[800],
                              duration: const Duration(seconds: 2),
                              behavior: SnackBarBehavior.floating,
                            ),
                          );
                        }
                      },
                      child: HciStatusBadge(
                        label: isOnline ? 'Online' : 'Offline',
                        tone:
                            isOnline ? HciBadgeTone.ok : HciBadgeTone.neutral,
                        pulseDot: isOnline,
                      ),
                    );
                  },
                ),
              ],
            );
          },
        ),
      ),
      body: HciModuleCanvas(
        child: SingleChildScrollView(
          physics: const BouncingScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 28),
          child: HciResponsiveContainer(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                  // -------- Live Real-Time Firebase Metrics & Needs Action --------
                  StreamBuilder<QuerySnapshot>(
                    stream: _incomingRequestsStream ?? const Stream.empty(),
                    builder: (context, snapshot) {
                      int newRequestsCount = 0;
                      int activeOrdersCount = 0;
                      int completedOrdersCount = 0;
                      List<Map<String, dynamic>> pendingList = [];

                      if (snapshot.hasData && snapshot.data != null) {
                        final docs = snapshot.data!.docs;

                        for (var doc in docs) {
                          final data = doc.data() as Map<String, dynamic>;
                          final item = {
                            "orderId": doc.id,
                            ...data,
                          };
                          final status =
                              BrokerOrderStatus.normalize(data["status"]);

                          if (BrokerOrderStatus.pending.contains(status)) {
                            newRequestsCount++;
                            pendingList.add(item);
                          } else if (BrokerOrderStatus.active
                              .contains(status)) {
                            activeOrdersCount++;
                          } else if (BrokerOrderStatus.completed
                              .contains(status)) {
                            completedOrdersCount++;
                          }
                        }
                        pendingList.sort((a, b) {
                          final DateTime? da =
                              BrokerDateFormatter.requestCreatedAt(a);
                          final DateTime? db =
                              BrokerDateFormatter.requestCreatedAt(b);
                          if (da == null && db == null) return 0;
                          if (da == null) return 1;
                          if (db == null) return -1;
                          return db.compareTo(da);
                        });
                        if (!_didSyncBrokerStats && currentBrokerId.isNotEmpty) {
                          _didSyncBrokerStats = true;
                          BrokerStatsService().recomputeFromIncomingRequests(currentBrokerId);
                        }
                      }

                      final bool isWaiting =
                          snapshot.connectionState == ConnectionState.waiting &&
                          !snapshot.hasData;

                      return BlocBuilder<BrokerDriverNetworkCubit, BrokerDriverNetworkState>(
                        builder: (context, netState) {
                          final fleet = netState is BrokerDriverNetworkLoadedState
                              ? netState.drivers
                              : const <Map<String, dynamic>>[];
                          int onlineDrivers = 0;
                          int onRideDrivers = 0;
                          for (final d in fleet) {
                            final pr = BrokerDriverNetworkCubit.evaluatePresence(d);
                            if (pr.isOnTrip) {
                              onRideDrivers++;
                            } else if (pr.isOnline && pr.isEmailVerified && pr.isNetworkActive) {
                              onlineDrivers++;
                            }
                          }
                          final fleetLabel = '$onlineDrivers / ${fleet.length}';

                          return Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              // ── 2x2 KPI Grid matching HTML `broker_home` ──
                              Row(
                                children: [
                                  Expanded(
                                    child: _StatCard(
                                      value: newRequestsCount.toString(),
                                      label: 'Incoming',
                                      icon: Icons.inbox_outlined,
                                      tone: HciKpiTone.amber,
                                      isLoading: isWaiting,
                                    ),
                                  ),
                                  const SizedBox(width: 10),
                                  Expanded(
                                    child: _StatCard(
                                      value: activeOrdersCount.toString(),
                                      label: 'Active trips',
                                      icon: Icons.route_outlined,
                                      tone: HciKpiTone.blue,
                                      isLoading: isWaiting,
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 10),
                              Row(
                                children: [
                                  Expanded(
                                    child: _StatCard(
                                      value: fleetLabel,
                                      label: 'Online fleet',
                                      icon: Icons.local_shipping_outlined,
                                      tone: HciKpiTone.mint,
                                      isLoading: netState is BrokerDriverNetworkLoadingState,
                                    ),
                                  ),
                                  const SizedBox(width: 10),
                                  Expanded(
                                    child: _StatCard(
                                      value: completedOrdersCount.toString(),
                                      label: 'Completed',
                                      icon: Icons.trending_up_rounded,
                                      tone: HciKpiTone.indigo,
                                      isLoading: isWaiting,
                                    ),
                                  ),
                                ],
                              ),

                              const SizedBox(height: 20),

                              // -------- Needs Action Section --------
                              Row(
                                children: [
                                  Text(
                                    'Needs Action',
                                    style: AppTextStyles.display(
                                      size: 14,
                                      weight: FontWeight.w700,
                                      color: p.textPrimary,
                                    ),
                                  ),
                                  const Spacer(),
                                  InkWell(
                                    onTap: () {
                                      Navigator.push(
                                        context,
                                        MaterialPageRoute(
                                          builder: (_) => const BrokerOrderPage(
                                            showBackButton: true,
                                            initialTabIndex: 1,
                                          ),
                                        ),
                                      );
                                    },
                                    child: Text(
                                      'See all',
                                      style: AppTextStyles.display(
                                        size: 12.5,
                                        weight: FontWeight.w700,
                                        color: p.accent,
                                      ),
                                    ),
                                  ),
                                ],
                              ),

                              const SizedBox(height: 10),

                              if (isWaiting)
                                const Padding(
                                  padding: EdgeInsets.symmetric(vertical: 8),
                                  child: BrokerIncomingReqListSkeleton(count: 2),
                                )
                              else if (pendingList.isEmpty)
                                HciCard(
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 20, vertical: 28),
                                  child: SizedBox(
                                    width: double.infinity,
                                    child: Column(
                                      mainAxisAlignment: MainAxisAlignment.center,
                                      children: [
                                        Container(
                                          padding: const EdgeInsets.all(14),
                                          decoration: BoxDecoration(
                                            color: p.accentSoft,
                                            shape: BoxShape.circle,
                                          ),
                                          child: Icon(
                                            Icons.inbox_outlined,
                                            size: 30,
                                            color: p.accent,
                                          ),
                                        ),
                                        const SizedBox(height: 10),
                                        Text(
                                          'No Pending Requests',
                                          style: AppTextStyles.display(
                                            size: 14.5,
                                            weight: FontWeight.w700,
                                            color: p.textPrimary,
                                          ),
                                        ),
                                        const SizedBox(height: 4),
                                        Text(
                                          'Incoming shipment requests will appear here in real time.',
                                          textAlign: TextAlign.center,
                                          style: AppTextStyles.body(
                                            size: 12,
                                            color: p.textSecondary,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                )
                              else
                                ListView.builder(
                                  shrinkWrap: true,
                                  padding: EdgeInsets.zero,
                                  physics: const NeverScrollableScrollPhysics(),
                                  itemCount: pendingList.length,
                                  itemBuilder: (context, index) {
                                    final request = pendingList[index];

                                    return BrokerIcomingReqContainer(
                                      orderNumber:
                                          (request["orderNo"] ?? "").toString(),
                                      pickupLocation:
                                          (request["pickupCity"] ?? "").toString(),
                                      dropLocation:
                                          (request["dropCity"] ?? "").toString(),
                                      date: BrokerDateFormatter.formatRequestDate(
                                          request),
                                      status: (request["status"] ?? "pending")
                                          .toString(),
                                      weight: (request["weight"] ?? "").toString(),
                                      itemType: (request["itemType"] ??
                                              request["item_type"] ??
                                              "")
                                          .toString(),
                                      vehicleType: (request["vehicleType"] ??
                                              request["vehicle_type"] ??
                                              "")
                                          .toString(),
                                      isNew: request["broker_viewed_at"] == null,
                                      orderId:
                                          (request["orderId"] ?? "").toString(),
                                      onTap: () {
                                        Navigator.push(
                                          context,
                                          MaterialPageRoute(
                                            builder: (context) => OrderDetailsPage(
                                              orderReqData: request,
                                            ),
                                          ),
                                        );
                                      },
                                      onSubmitQuote: () {
                                        Navigator.push(
                                          context,
                                          MaterialPageRoute(
                                            builder: (context) => OrderDetailsPage(
                                              orderReqData: request,
                                            ),
                                          ),
                                        );
                                      },
                                      onReject: () async {
                                        await context
                                            .read<BrokerCubit>()
                                            .rejectRequest(request);
                                        if (context.mounted) {
                                          ScaffoldMessenger.of(context)
                                              .showSnackBar(
                                            SnackBar(
                                              content: Text(
                                                  "Request #${request['orderNo'] ?? ''} Rejected"),
                                              backgroundColor: HciBrand.coral,
                                            ),
                                          );
                                        }
                                      },
                                    );
                                  },
                                ),

                              const SizedBox(height: 14),

                              // ── Fleet Live Map Launcher matching HTML ──
                              HciCard(
                                onTap: () => Navigator.push(
                                  context,
                                  MaterialPageRoute(
                                    builder: (_) => const BrokerFleetLiveMapPage(),
                                  ),
                                ),
                                padding: const EdgeInsets.all(14),
                                child: Row(
                                  children: [
                                    Container(
                                      width: 38,
                                      height: 38,
                                      decoration: BoxDecoration(
                                        color: p.accentSoft,
                                        borderRadius: BorderRadius.circular(10),
                                      ),
                                      child: Icon(
                                        Icons.map_outlined,
                                        color: p.accent,
                                        size: 20,
                                      ),
                                    ),
                                    const SizedBox(width: 12),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment: CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            'Fleet Live Map',
                                            style: AppTextStyles.display(
                                              size: 13.5,
                                              weight: FontWeight.w700,
                                              color: p.textPrimary,
                                            ),
                                          ),
                                          Text(
                                            '$onlineDrivers online · $onRideDrivers on active trip',
                                            style: AppTextStyles.body(
                                              size: 11.5,
                                              color: p.textMuted,
                                              tabular: true,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                    Icon(
                                      Icons.chevron_right_rounded,
                                      color: p.textMuted,
                                      size: 20,
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          );
                        },
                      );
                    },
                  ),
                ],
            ),
          ),
        ),
      ),
    );
  }
}

class _StatCard extends StatelessWidget {
  final String value;
  final String label;
  final IconData icon;
  final HciKpiTone tone;
  final bool isLoading;

  const _StatCard({
    required this.value,
    required this.label,
    required this.icon,
    required this.tone,
    this.isLoading = false,
  });

  @override
  Widget build(BuildContext context) {
    final p = HciModulePalette.of(context);
    if (!isLoading) {
      return HciKpiTile(
        tone: tone,
        label: label,
        value: value,
        icon: icon,
        centered: true,
      );
    }
    return HciCard(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 14),
      radius: 14,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, color: p.accent, size: 17),
          const SizedBox(height: 8),
          const ShimmerBox(
            width: 30,
            height: 20,
            borderRadius: BorderRadius.all(Radius.circular(6)),
          ),
          const SizedBox(height: 6),
          Text(
            label,
            textAlign: TextAlign.center,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: AppTextStyles.body(
              size: 10.5,
              weight: FontWeight.w600,
              color: p.textSecondary,
            ),
          ),
        ],
      ),
    );
  }
}


