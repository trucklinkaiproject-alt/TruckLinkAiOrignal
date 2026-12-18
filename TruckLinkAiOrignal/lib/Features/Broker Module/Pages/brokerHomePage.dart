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
import 'package:trucklinkai_orignal/Features/Broker%20Module/Pages/brokerChatInboxPage.dart';
import 'package:trucklinkai_orignal/Features/Broker%20Module/Pages/brokerOrderPage.dart';
import 'package:trucklinkai_orignal/Features/Broker%20Module/Pages/orderDetailPage.dart';
import 'package:trucklinkai_orignal/Features/Broker%20Module/bloc/brokerBloc/brokerCubit.dart';
import 'package:trucklinkai_orignal/Features/Broker%20Module/bloc/brokerBloc/brokerStates.dart';
import 'package:trucklinkai_orignal/Features/Broker%20Module/utils/brokerDateFormatter.dart';
import 'package:trucklinkai_orignal/Features/Broker%20Module/utils/brokerOrderStatus.dart';
import 'package:trucklinkai_orignal/Features/Broker%20Module/widgets/brokerincomingreqcontainer.dart';

class BrokerHomePage extends StatefulWidget {
  const BrokerHomePage({super.key});

  @override
  State<BrokerHomePage> createState() => _BrokerHomePageState();
}

class _BrokerHomePageState extends State<BrokerHomePage> {
  Stream<QuerySnapshot>? _chatStream;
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
      _chatStream = FirebaseFirestore.instance
          .collection("chats")
          .where("participants", arrayContains: currentBrokerId)
          .snapshots();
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
    });
  }

  @override
  Widget build(BuildContext context) {
    final p = HciModulePalette.of(context);
    final String currentBrokerId =
        FirebaseAuth.instance.currentUser?.uid ?? '';

    return Scaffold(
      floatingActionButton: StreamBuilder<QuerySnapshot>(
        stream: _chatStream ?? const Stream.empty(),
        builder: (context, chatSnap) {
          int totalUnreadChats = 0;
          if (chatSnap.hasData && chatSnap.data != null) {
            for (var doc in chatSnap.data!.docs) {
              final data = doc.data() as Map<String, dynamic>;
              final int unread =
                  (data['unreadCount_$currentBrokerId'] as num?)?.toInt() ?? 0;
              if (unread > 0) {
                totalUnreadChats += unread;
              }
            }
          }

          return FloatingActionButton.extended(
            backgroundColor: p.accent,
            foregroundColor: Colors.white,
            elevation: 4,
            onPressed: () {
              Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (_) => const BrokerChatInboxPage(),
                ),
              );
            },
            icon: Stack(
              clipBehavior: Clip.none,
              children: [
                const Icon(Icons.chat_bubble_outline_rounded,
                    color: Colors.white, size: 20),
                if (totalUnreadChats > 0)
                  Positioned(
                    top: -6,
                    right: -8,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 5, vertical: 2),
                      decoration: BoxDecoration(
                        color: HciBrand.coral,
                        borderRadius: BorderRadius.circular(10),
                      ),
                      constraints:
                          const BoxConstraints(minWidth: 18, minHeight: 14),
                      child: Text(
                        totalUnreadChats > 99 ? '99+' : '$totalUnreadChats',
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 9.5,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
            label: Text(
              totalUnreadChats > 0 ? "Chat ($totalUnreadChats)" : "Messages",
              style: AppTextStyles.display(
                size: 13,
                weight: FontWeight.w700,
                color: Colors.white,
              ),
            ),
          );
        },
      ),
      body: HciModuleCanvas(
        child: CustomScrollView(
          physics: const BouncingScrollPhysics(),
          slivers: [
            // -------- HCI Header --------
            SliverToBoxAdapter(
              child: Container(
                padding: EdgeInsets.fromLTRB(
                  16,
                  MediaQuery.of(context).padding.top + 12,
                  16,
                  16,
                ),
                decoration: BoxDecoration(
                  gradient: p.headerGradient,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Container(
                          width: 42,
                          height: 42,
                          decoration: BoxDecoration(
                            color: Colors.white.withValues(alpha: 0.16),
                            borderRadius: BorderRadius.circular(13),
                          ),
                          child: const Icon(
                            Icons.hub_rounded,
                            color: Colors.white,
                            size: 22,
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              BlocBuilder<BrokerCubit, BrokerState>(
                                builder: (context, state) {
                                  final name = state is BrokerLoadedState
                                      ? state.userData
                                      : "Broker";
                                  return Text(
                                    name ?? "Broker",
                                    overflow: TextOverflow.ellipsis,
                                    style: AppTextStyles.display(
                                      size: 17,
                                      weight: FontWeight.w800,
                                      color: Colors.white,
                                    ),
                                  );
                                },
                              ),
                              Text(
                                "Broker Command Center",
                                style: AppTextStyles.body(
                                  size: 11.5,
                                  color: Colors.white.withValues(alpha: 0.78),
                                ),
                              ),
                            ],
                          ),
                        ),

                        // Notification Bell
                        StreamBuilder<QuerySnapshot>(
                          stream: _notifStream ?? const Stream.empty(),
                          builder: (context, notifSnap) {
                            final unreadCount =
                                notifSnap.data?.docs.length ?? 0;
                            return Padding(
                              padding: const EdgeInsets.only(right: 8),
                              child: HciHeaderPill(
                                onTap: () {
                                  Navigator.push(
                                    context,
                                    MaterialPageRoute(
                                        builder: (_) => const BrokerAlertPage()),
                                  );
                                },
                                child: Stack(
                                  clipBehavior: Clip.none,
                                  children: [
                                    const Icon(
                                      Icons.notifications_none_rounded,
                                      color: Colors.white,
                                      size: 19,
                                    ),
                                    if (unreadCount > 0)
                                      Positioned(
                                        top: -4,
                                        right: -5,
                                        child: Container(
                                          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
                                          decoration: const BoxDecoration(
                                            color: HciBrand.coral,
                                            shape: BoxShape.circle,
                                          ),
                                          child: Text(
                                            unreadCount > 9 ? '9+' : '$unreadCount',
                                            style: const TextStyle(
                                              color: Colors.white,
                                              fontSize: 8.5,
                                              fontWeight: FontWeight.w800,
                                            ),
                                          ),
                                        ),
                                      ),
                                  ],
                                ),
                              ),
                            );
                          },
                        ),

                        // Real-Time Broker Availability Control (Online / Offline)
                        StreamBuilder<DocumentSnapshot>(
                          stream: _brokerDocStream ?? const Stream.empty(),
                          builder: (context, bSnap) {
                            final bData = bSnap.data?.data() as Map<String, dynamic>? ?? {};
                            final String currentStatus = (bData['availability_status'] ?? bData['status'] ?? 'online')
                                .toString()
                                .toLowerCase();
                            final bool isOnline = currentStatus != 'offline';

                            return InkWell(
                              borderRadius: BorderRadius.circular(20),
                              onTap: () async {
                                final newStatus = isOnline ? 'offline' : 'online';
                                await context.read<BrokerCubit>().updateBrokerAvailability(newStatus);
                                if (context.mounted) {
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    SnackBar(
                                      content: Text(
                                        newStatus == 'online'
                                            ? "You are now Online & Active ✓"
                                            : "You are now Offline",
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
                                label: isOnline ? "Online" : "Offline",
                                tone: isOnline ? HciBadgeTone.ok : HciBadgeTone.neutral,
                                pulseDot: isOnline,
                              ),
                            );
                          },
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),

            SliverPadding(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 92),
              sliver: SliverToBoxAdapter(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                  // -------- Live Real-Time Firebase Metrics --------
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
                        // Newest requests first, by their real creation time.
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

                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          // Stat Cards Row (preserves ShimmerBox when loading)
                          Row(
                            children: [
                              Expanded(
                                child: _StatCard(
                                  value: newRequestsCount.toString(),
                                  label: "New Requests",
                                  icon: Icons.mark_email_unread_rounded,
                                  tone: HciKpiTone.amber,
                                  isLoading: isWaiting,
                                ),
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: _StatCard(
                                  value: activeOrdersCount.toString(),
                                  label: "Active Orders",
                                  icon: Icons.local_shipping_rounded,
                                  tone: HciKpiTone.blue,
                                  isLoading: isWaiting,
                                ),
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: _StatCard(
                                  value: completedOrdersCount.toString(),
                                  label: "Completed",
                                  icon: Icons.check_circle_rounded,
                                  tone: HciKpiTone.mint,
                                  isLoading: isWaiting,
                                ),
                              ),
                            ],
                          ),

                          const SizedBox(height: 22),

                          // -------- Incoming Requests Feed --------
                          Row(
                            children: [
                              Text(
                                "Needs Action",
                                style: AppTextStyles.display(
                                  size: 16,
                                  weight: FontWeight.w800,
                                  color: p.textPrimary,
                                ),
                              ),
                              const SizedBox(width: 8),
                              if (isWaiting)
                                const ShimmerBox(
                                  width: 64,
                                  height: 20,
                                  borderRadius:
                                      BorderRadius.all(Radius.circular(12)),
                                )
                              else
                                HciStatusBadge(
                                  label: "${pendingList.length} Pending",
                                  tone: HciBadgeTone.info,
                                ),
                              const Spacer(),
                              InkWell(
                                onTap: () {
                                  Navigator.push(
                                    context,
                                    MaterialPageRoute(
                                      builder: (_) => const BrokerOrderPage(
                                        showBackButton: true,
                                        initialTabIndex: 1, // Pending
                                      ),
                                    ),
                                  );
                                },
                                child: Text(
                                  "See all",
                                  style: AppTextStyles.display(
                                    size: 12.5,
                                    weight: FontWeight.w700,
                                    color: p.accent,
                                  ),
                                ),
                              ),
                            ],
                          ),

                          const SizedBox(height: 12),

                          if (isWaiting)
                            const Padding(
                              padding: EdgeInsets.symmetric(vertical: 8),
                              child: BrokerIncomingReqListSkeleton(count: 3),
                            )
                          else if (pendingList.isEmpty)
                            HciCard(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 20, vertical: 34),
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
                                        size: 34,
                                        color: p.accent,
                                      ),
                                    ),
                                    const SizedBox(height: 12),
                                    Text(
                                      "No Pending Requests",
                                      style: AppTextStyles.display(
                                        size: 15,
                                        weight: FontWeight.w700,
                                        color: p.textPrimary,
                                      ),
                                    ),
                                    const SizedBox(height: 4),
                                    Text(
                                      "Incoming requests from shippers will appear here in real time",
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
                        ],
                      );
                    },
                  ),
                ],
                ),
              ),
            ),
          ],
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


