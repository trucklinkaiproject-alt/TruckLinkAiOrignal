
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:trucklinkai_orignal/Core/Widgets/appSkeleton.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:trucklinkai_orignal/Core/Constants/appColors.dart';
import 'package:trucklinkai_orignal/Core/Theme/themeCubit.dart';
import 'package:trucklinkai_orignal/Core/Widgets/offerCard.dart';
import 'package:trucklinkai_orignal/Features/User%20Module/Pages/brokerListPage.dart';
import 'package:trucklinkai_orignal/Features/User%20Module/Pages/createorderpage.dart';
import 'package:trucklinkai_orignal/Features/User%20Module/Pages/savedAddressesPage.dart';
import 'package:trucklinkai_orignal/Features/User%20Module/Pages/shipperOrderDetailPage.dart';
import 'package:trucklinkai_orignal/Features/User%20Module/Pages/userChatInboxPage.dart';
import 'package:trucklinkai_orignal/Features/User%20Module/Widgets/ordercontainer.dart';
import 'package:trucklinkai_orignal/Features/User%20Module/bloc/OrderDetailBloc/orderDetailState.dart';
import 'package:trucklinkai_orignal/Features/User%20Module/bloc/OrderDetailBloc/orderDetialCubit.dart';
import 'package:trucklinkai_orignal/Features/User%20Module/bloc/userBloc/usercubit.dart';
import 'package:trucklinkai_orignal/Features/User%20Module/bloc/userBloc/userstate.dart';
import 'package:trucklinkai_orignal/Core/Widgets/pendingSyncBanner.dart';

class ShipperHomePage extends StatefulWidget {
  const ShipperHomePage({super.key});

  @override
  State<ShipperHomePage> createState() => _ShipperHomePageState();
}

class _ShipperHomePageState extends State<ShipperHomePage> {
  bool _dialogShowing = false;
  Stream<QuerySnapshot>? _chatStream;
  Stream<DocumentSnapshot<Map<String, dynamic>>>? _userDocStream;

  @override
  void initState() {
    super.initState();
    final uid = FirebaseAuth.instance.currentUser?.uid;
    if (uid != null && uid.isNotEmpty) {
      context.read<ThemeCubit>().loadTheme(uid: uid);
      _userDocStream = FirebaseFirestore.instance.collection("User").doc(uid).snapshots();
      _chatStream = FirebaseFirestore.instance
          .collection("chats")
          .where("participants", arrayContains: uid)
          .limit(30)
          .snapshots();
    }
    context.read<UserCubit>().fetchUserData().then((_) {
      if (!mounted) return;
      context.read<OrderDetailCubit>().fetchOrderDetails(
        context.read<UserCubit>().userId,
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final onSurface = theme.colorScheme.onSurface;
    final muted = theme.colorScheme.onSurfaceVariant;
    return Scaffold(
      backgroundColor: theme.scaffoldBackgroundColor,
      body: BlocListener<UserCubit, UserState>(
        listener: (context, state) async {
          if (state is BrokerOfferState && !_dialogShowing) {
            if (!context.mounted) return;
            _dialogShowing = true;

            final req = state.requestData;
            final String brokerId = (req["brokerId"] ?? "").toString();
            final String brokerName = (req["brokerName"] ?? "Broker").toString();
            final String fareStr = "${req["brokerOffer"] ?? req["fare"] ?? req["quoteAmount"] ?? "0"}";
            final double brokerRating = (req["brokerRating"] as num?)?.toDouble() ?? 4.8;
            final double? pickupLat = (req["pickupLat"] ?? req["pickup_lat"] as num?)?.toDouble();
            final double? pickupLng = (req["pickupLng"] ?? req["pickup_lng"] as num?)?.toDouble();
            final String? assignedDriverId = (req["assigned_driver_id"] ??
                    req["assignedDriverId"] ??
                    req["driver_id"] ??
                    req["driverId"])
                ?.toString();
            final String? requiredVehicleType =
                (req["vehicleType"] ?? req["vehicle_type"])?.toString();

            await showDialog(
              context: context,
              barrierDismissible: false,
              builder: (dialogContext) {
                return Dialog(
                  backgroundColor: Colors.transparent,
                  insetPadding: const EdgeInsets.symmetric(horizontal: 20),
                  child: OfferCard(
                    brokerId: brokerId,
                    brokerName: brokerName,
                    fare: fareStr,
                    rating: brokerRating,
                    pickupLat: pickupLat,
                    pickupLng: pickupLng,
                    assignedDriverId: assignedDriverId,
                    requiredVehicleType: requiredVehicleType,
                    onAccept: () {
                      context.read<UserCubit>().acceptOffer(
                        req["requestId"] ?? req["orderId"] ?? "",
                      );
                      Navigator.of(dialogContext).pop();
                    },
                    onReject: () {
                      context.read<UserCubit>().rejectOffer(
                        req["requestId"] ?? req["orderId"] ?? "",
                      );
                      Navigator.of(dialogContext).pop();
                    },
                  ),
                );
              },
            );

            if (mounted) {
              _dialogShowing = false;
            }
          }
        },
        child: SafeArea(
          child: LayoutBuilder(
            builder: (context, constraints) {
              final width = constraints.maxWidth;
              final bool isMobile = width < 600;
              final double horizontalPadding = isMobile ? 22 : width * 0.12;

              return SingleChildScrollView(
                padding: EdgeInsets.fromLTRB(
                  horizontalPadding,
                  15,
                  horizontalPadding,
                  24,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const PendingSyncBanner(),
                    Row(
                      children: [
                        StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
                          stream: _userDocStream ?? const Stream.empty(),
                          builder: (context, userSnap) {
                            final uData = userSnap.data?.data();
                            final String avatarUrl = (uData?['profile_image_url'] ??
                                    uData?['profileImage'] ??
                                    uData?['photoUrl'] ??
                                    '')
                                .toString()
                                .trim();
                            return Container(
                              width: 46,
                              height: 46,
                              decoration: BoxDecoration(
                                color: Appcolors.primaryBlue,
                                borderRadius: BorderRadius.circular(14),
                                image: avatarUrl.isNotEmpty
                                    ? DecorationImage(
                                        image: NetworkImage(avatarUrl),
                                        fit: BoxFit.cover,
                                      )
                                    : null,
                              ),
                              child: avatarUrl.isEmpty
                                  ? const Icon(
                                      Icons.person_outline_sharp,
                                      color: Colors.white,
                                      size: 22,
                                    )
                                  : null,
                            );
                          },
                        ),
                        const SizedBox(width: 14),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              BlocBuilder<UserCubit, UserState>(
                                builder: (context, state) {
                                  // Cached session name survives loading/offer
                                  // states, so the greeting never blinks.
                                  final name = context.read<UserCubit>().nameFor(state);
                                  return Text(
                                    name.isNotEmpty ? "Hello, $name !" : "Hello !",
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      color: onSurface,
                                      fontSize: 16,
                                      fontWeight: FontWeight.w800,
                                    ),
                                  );
                                },
                              ),
                              const SizedBox(height: 2),
                              Text(
                                "User Dashboard",
                                style: TextStyle(
                                  color: muted,
                                  fontSize: 12.5,
                                ),
                              ),
                            ],
                          ),
                        ),
                        // Real-time Chat Entry Point with Unread Badge
                        StreamBuilder<QuerySnapshot>(
                          stream: _chatStream ?? const Stream.empty(),
                          builder: (context, chatSnap) {
                            int totalUnread = 0;
                            final currentUid = FirebaseAuth.instance.currentUser?.uid ?? '';
                            if (chatSnap.hasData && chatSnap.data != null && currentUid.isNotEmpty) {
                              for (final doc in chatSnap.data!.docs) {
                                final d = doc.data() as Map<String, dynamic>? ?? {};
                                final count = d['unreadCount_$currentUid'] ?? 0;
                                if (count is num) {
                                  totalUnread += count.toInt();
                                }
                              }
                            }

                            return InkWell(
                              borderRadius: BorderRadius.circular(14),
                              onTap: () {
                                Navigator.push(
                                  context,
                                  MaterialPageRoute(
                                    builder: (context) => const UserChatInboxPage(),
                                  ),
                                );
                              },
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
                                child: Stack(
                                  alignment: Alignment.center,
                                  children: [
                                    Icon(
                                      Icons.chat_bubble_outline_rounded,
                                      color: onSurface,
                                      size: 20,
                                    ),
                                    if (totalUnread > 0)
                                      Positioned(
                                        top: 5,
                                        right: 5,
                                        child: Container(
                                          padding: const EdgeInsets.all(4),
                                          decoration: const BoxDecoration(
                                            color: Appcolors.primaryBlue,
                                            shape: BoxShape.circle,
                                          ),
                                          child: Text(
                                            totalUnread > 9 ? "9+" : "$totalUnread",
                                            style: const TextStyle(
                                              color: Colors.white,
                                              fontSize: 9,
                                              fontWeight: FontWeight.w900,
                                              height: 1,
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
                      ],
                    ),

                    SizedBox(height: isMobile ? 26 : 34),

                   
                    Text(
                      "Book Your Shipment\nwith ease",
                      style: TextStyle(
                        color: onSurface,
                        fontSize: 24,
                        fontWeight: FontWeight.w800,
                        height: 1.25,
                      ),
                    ),

                    const SizedBox(height: 18),

                    SizedBox(
                      width: double.infinity,
                      child: _HeroActionCard(
                        title1: "Create",
                        title2: "Shipment",
                        icon: Icons.add_circle_outline,
                        filled: true,
                        onTap: () {
                          Navigator.push(
                            context,
                            MaterialPageRoute(
                              builder: (context) => const CreateOrderPage(),
                            ),
                          );
                        },
                      ),
                    ),

                    SizedBox(height: isMobile ? 28 : 34),

                    Text(
                      "Quick Actions",
                      style: TextStyle(
                        color: onSurface,
                        fontSize: 15,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Expanded(
                          child: _QuickActionCard(
                           onTap: () {
                              Navigator.push(
                                context,
                                MaterialPageRoute(
                                  builder: (context) => const BrokerListPage(),
                                ),
                              );
                            },
                            label: "All Brokers",
                            icon: Icons.people_alt_rounded,
                            color: theme.colorScheme.secondary,
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: _QuickActionCard(
                            onTap: () {
                              Navigator.push(
                                context,
                                MaterialPageRoute(
                                  builder: (context) => const SavedAddressesPage(),
                                ),
                              );
                            },
                            label: "Saved Address",
                            icon: Icons.bookmark_outline_rounded,
                            color: Appcolors.primaryBlue,
                          ),
                        ),
                      ],
                    ),

                    SizedBox(height: isMobile ? 28 : 34),

                    Text(
                      "Recent Orders",
                      style: TextStyle(
                        color: onSurface,
                        fontSize: 15,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 14),
                    BlocBuilder<OrderDetailCubit, OrderDetailState>(
                      builder: (context, state) {
                        if (state is OrderDetailLoadedState) {
                          final orders = state.orderDetails;

                          if (orders.isEmpty) {
                            return Padding(
                              padding: const EdgeInsets.symmetric(
                                vertical: 30,
                              ),
                              child: Center(
                                child: Text(
                                  "No Orders Available",
                                  style: TextStyle(
                                    color: Colors.grey[500],
                                    fontSize: 13.5,
                                  ),
                                ),
                              ),
                            );
                          }

                          final lastOrders = orders.length > 2
                              ? orders
                                    .sublist(orders.length - 2)
                                    .reversed
                                    .toList()
                              : orders.reversed.toList();

                          return ListView.builder(
                            shrinkWrap: true,
                            physics: const NeverScrollableScrollPhysics(),
                            itemCount: lastOrders.length,
                            itemBuilder: (context, index) {
                              final order = lastOrders[index];

                              return Padding(
                                padding: const EdgeInsets.only(bottom: 12),
                                child: OrderContainer(
                                  onTap: () {
                                    Navigator.push(
                                      context,
                                      MaterialPageRoute(
                                        builder: (context) => ShipperOrderDetailPage(
                                         orderDetails:order,
                                        ),
                                      ),
                                    );
                                  },
                                  orderNumber: order["orderNo"] ?? "",
                                  pickupLocation: order["pickupCity"] ?? "",
                                  dropLocation: order["dropCity"] ?? "",
                                  date: order["date"] ?? "not specified",
                                  status: order["status"] ?? "",
                                ),
                              );
                            },
                          );
                        }
                        return const Padding(
                          padding: EdgeInsets.symmetric(vertical: 8),
                          child: OrderListSkeleton(
                            count: 3,
                            padding: EdgeInsets.zero,
                          ),
                        );
                      },
                    ),
                  ],
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}


class _HeroActionCard extends StatelessWidget {
  final String title1;
  final String title2;
  final IconData icon;
  final bool filled;
  final VoidCallback? onTap;

  const _HeroActionCard({
    required this.title1,
    required this.title2,
    required this.icon,
    required this.filled,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      borderRadius: BorderRadius.circular(18),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: filled ? Appcolors.primaryBlue : Colors.white,
          borderRadius: BorderRadius.circular(18),
          boxShadow: [
            BoxShadow(
              color: (filled ? Appcolors.primaryBlue : Colors.black)
                  .withValues(alpha: filled ? 0.18 : 0.04),
              blurRadius: 12,
              offset: const Offset(0, 4),
            ),
          ],
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              width: 38,
              height: 38,
              decoration: BoxDecoration(
                color: filled
                    ? Colors.white.withValues(alpha: 0.18)
                    : Appcolors.primaryBlue.withValues(alpha: 0.1),
                borderRadius: BorderRadius.circular(11),
              ),
              child: Icon(
                icon,
                color: filled ? Colors.white : Appcolors.primaryBlue,
                size: 20,
              ),
            ),
            const SizedBox(height: 16),
            Text(
              title1,
              style: TextStyle(
                color: filled ? Colors.white : Theme.of(context).colorScheme.onSurface,
                fontSize: 15.5,
                fontWeight: FontWeight.w800,
              ),
            ),
            Text(
              title2,
              style: TextStyle(
                color: filled ? Colors.white.withValues(alpha: 0.9) : Colors.grey[600],
                fontSize: 15.5,
                fontWeight: FontWeight.w800,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _QuickActionCard extends StatelessWidget {
  final String label;
  final IconData icon;
  final Color color;
  final VoidCallback? onTap;

  const _QuickActionCard({
    required this.onTap,
    required this.label,
    required this.icon,
    required this.color,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 16, horizontal: 12),
        decoration: BoxDecoration(
          color: theme.cardColor,
          borderRadius: BorderRadius.circular(16),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.04),
              blurRadius: 10,
              offset: const Offset(0, 3),
            ),
          ],
        ),
        child: Column(
          children: [
            Container(
              width: 34,
              height: 34,
              decoration: BoxDecoration(
                color: color.withValues(alpha: 0.1),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Icon(icon, color: color, size: 18),
            ),
            const SizedBox(height: 10),
            Text(
              label,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w700,
                color: theme.colorScheme.onSurface,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
