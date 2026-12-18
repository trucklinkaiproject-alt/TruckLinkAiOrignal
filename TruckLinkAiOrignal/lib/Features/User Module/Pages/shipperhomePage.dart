import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:trucklinkai_orignal/Core/Constants/app_text_styles.dart';
import 'package:trucklinkai_orignal/Core/Theme/hciTokens.dart';
import 'package:trucklinkai_orignal/Core/Theme/themeCubit.dart';
import 'package:trucklinkai_orignal/Core/Widgets/appSkeleton.dart';
import 'package:trucklinkai_orignal/Core/Widgets/hciComponents.dart';
import 'package:trucklinkai_orignal/Core/Widgets/offerCard.dart';
import 'package:trucklinkai_orignal/Core/Widgets/pendingSyncBanner.dart';
import 'package:trucklinkai_orignal/Features/User%20Module/Pages/brokerListPage.dart';
import 'package:trucklinkai_orignal/Features/User%20Module/Pages/createorderpage.dart';
import 'package:trucklinkai_orignal/Features/User%20Module/Pages/orderTrackingPage.dart';
import 'package:trucklinkai_orignal/Features/User%20Module/Pages/savedAddressesPage.dart';
import 'package:trucklinkai_orignal/Features/User%20Module/Pages/shipperOrderDetailPage.dart';
import 'package:trucklinkai_orignal/Features/User%20Module/Pages/shipperalertpage.dart';
import 'package:trucklinkai_orignal/Features/User%20Module/Pages/shipperorderpage.dart';
import 'package:trucklinkai_orignal/Features/User%20Module/bloc/OrderDetailBloc/orderDetailState.dart';
import 'package:trucklinkai_orignal/Features/User%20Module/bloc/OrderDetailBloc/orderDetialCubit.dart';
import 'package:trucklinkai_orignal/Features/User%20Module/bloc/userBloc/usercubit.dart';
import 'package:trucklinkai_orignal/Features/User%20Module/bloc/userBloc/userstate.dart';

class ShipperHomePage extends StatefulWidget {
  const ShipperHomePage({super.key});

  @override
  State<ShipperHomePage> createState() => _ShipperHomePageState();
}

class _ShipperHomePageState extends State<ShipperHomePage> {
  bool _dialogShowing = false;
  Stream<QuerySnapshot>? _notifStream;
  Stream<QuerySnapshot>? _savedSitesStream;
  Stream<QuerySnapshot>? _brokersStream;

  @override
  void initState() {
    super.initState();
    final uid = FirebaseAuth.instance.currentUser?.uid;
    if (uid != null && uid.isNotEmpty) {
      context.read<ThemeCubit>().loadTheme(uid: uid);
      _notifStream = FirebaseFirestore.instance
          .collection('User')
          .doc(uid)
          .collection('Notifications')
          .where('is_read', isEqualTo: false)
          .limit(30)
          .snapshots();
      _savedSitesStream = FirebaseFirestore.instance
          .collection('User')
          .doc(uid)
          .collection('SavedAddresses')
          .snapshots();
    }
    _brokersStream = FirebaseFirestore.instance.collection('Broker').snapshots();
    context.read<UserCubit>().fetchUserData().then((_) {
      if (!mounted) return;
      context.read<OrderDetailCubit>().fetchOrderDetails(
            context.read<UserCubit>().userId,
          );
    });
  }

  String _timeGreeting() {
    final h = DateTime.now().hour;
    if (h < 12) return 'Good morning';
    if (h < 17) return 'Good afternoon';
    return 'Good evening';
  }

  ({int percent, String stageLabel}) _progressForOrder(Map<String, dynamic> o) {
    final s = (o['status'] ?? '').toString().toLowerCase().trim();
    if (s == 'completed' || s == 'delivered') {
      return (percent: 100, stageLabel: 'Delivered');
    }
    if (s == 'heading_to_drop' || s == 'in_transit' || s == 'in_progress') {
      final drop = (o['dropCity'] ?? o['drop_city'] ?? 'Destination').toString();
      return (percent: 62, stageLabel: 'En route to $drop');
    }
    if (s == 'arrived_at_pickup') {
      return (percent: 45, stageLabel: 'Driver at pickup');
    }
    if (s.contains('accept')) {
      return (percent: 32, stageLabel: 'Driver assigned');
    }
    if (s.contains('fare_offered') || s.contains('offer')) {
      return (percent: 20, stageLabel: 'Quote received');
    }
    return (percent: 12, stageLabel: 'Awaiting broker response');
  }

  int _countStatus(List<Map<String, dynamic>> orders, bool Function(String s) test) {
    return orders.where((o) {
      final s = (o['status'] ?? '').toString().toLowerCase();
      return test(s);
    }).length;
  }

  @override
  Widget build(BuildContext context) {
    final p = HciModulePalette.of(context);
    return Scaffold(
      appBar: HciAppBar(
        title: 'TruckLink AI',
        showBack: false,
        actions: [
          StreamBuilder<QuerySnapshot>(
            stream: _notifStream ?? const Stream.empty(),
            builder: (context, notifSnap) {
              final unread = notifSnap.data?.docs.length ?? 0;
              return HciHeaderPill(
                onTap: () => Navigator.push(
                  context,
                  MaterialPageRoute(builder: (_) => const ShipperAlertPage()),
                ),
                child: Stack(
                  clipBehavior: Clip.none,
                  children: [
                    const Icon(Icons.notifications_none_rounded, size: 17),
                    if (unread > 0)
                      Positioned(
                        top: -3,
                        right: -3,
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
              );
            },
          ),
        ],
      ),
      body: BlocListener<UserCubit, UserState>(
        listener: (context, state) async {
          if (state is BrokerOfferState && !_dialogShowing) {
            if (!context.mounted) return;
            _dialogShowing = true;

            final req = state.requestData;
            final String brokerId = (req['brokerId'] ?? '').toString();
            final String brokerName =
                (req['brokerName'] ?? 'Broker').toString();
            final String fareStr =
                '${req['brokerOffer'] ?? req['fare'] ?? req['quoteAmount'] ?? '0'}';
            final double brokerRating =
                (req['brokerRating'] as num?)?.toDouble() ?? 4.8;
            final double? pickupLat =
                (req['pickupLat'] ?? req['pickup_lat'] as num?)?.toDouble();
            final double? pickupLng =
                (req['pickupLng'] ?? req['pickup_lng'] as num?)?.toDouble();
            final String? assignedDriverId = (req['assigned_driver_id'] ??
                    req['assignedDriverId'] ??
                    req['driver_id'] ??
                    req['driverId'])
                ?.toString();
            final String? requiredVehicleType =
                (req['vehicleType'] ?? req['vehicle_type'])?.toString();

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
                            req['requestId'] ?? req['orderId'] ?? '',
                          );
                      Navigator.of(dialogContext).pop();
                    },
                    onReject: () {
                      context.read<UserCubit>().rejectOffer(
                            req['requestId'] ?? req['orderId'] ?? '',
                          );
                      Navigator.of(dialogContext).pop();
                    },
                  ),
                );
              },
            );
            if (mounted) _dialogShowing = false;
          }
        },
        child: HciModuleCanvas(
          child: SingleChildScrollView(
            padding: const EdgeInsets.only(bottom: 24),
            child: HciResponsiveContainer(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const PendingSyncBanner(),

                  // ── Top Greeting Row matching HTML `shipper_home` ──
                  Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              _timeGreeting(),
                              style: AppTextStyles.body(
                                size: 12,
                                color: p.textMuted,
                              ),
                            ),
                            BlocBuilder<UserCubit, UserState>(
                              builder: (context, state) {
                                final name =
                                    context.read<UserCubit>().nameFor(state);
                                return Text(
                                  name.isNotEmpty ? name : 'Shipper',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: AppTextStyles.display(
                                    size: 18,
                                    weight: FontWeight.w800,
                                    color: p.textPrimary,
                                  ),
                                );
                              },
                            ),
                          ],
                        ),
                      ),
                      BlocBuilder<OrderDetailCubit, OrderDetailState>(
                        builder: (context, orderState) {
                          if (orderState is! OrderDetailLoadedState) {
                            return const SizedBox.shrink();
                          }
                          final activeCount = _countStatus(
                            orderState.orderDetails,
                            (s) =>
                                s.contains('transit') ||
                                s.contains('accept') ||
                                s.contains('arrived') ||
                                s.contains('heading'),
                          );
                          return HciStatusBadge(
                            label: activeCount == 1
                                ? '1 Active Load'
                                : '$activeCount Active Loads',
                            tone: activeCount > 0
                                ? HciBadgeTone.ok
                                : HciBadgeTone.neutral,
                            pulseDot: activeCount > 0,
                          );
                        },
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),

                  // ── Hero Booking Card matching `.p-hero` ──
                  HciHeroCard(
                    padding: const EdgeInsets.all(18),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 10,
                                      vertical: 4,
                                    ),
                                    decoration: BoxDecoration(
                                      color: const Color(0x24FFFFFF),
                                      borderRadius: BorderRadius.circular(999),
                                      border: Border.all(
                                        color: const Color(0x33FFFFFF),
                                      ),
                                    ),
                                    child: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        const HciPulseDot(color: HciBrand.mint),
                                        const SizedBox(width: 6),
                                        Text(
                                          'DISPATCH LIVE',
                                          style: AppTextStyles.display(
                                            size: 10,
                                            weight: FontWeight.w700,
                                            color: Colors.white,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  const SizedBox(height: 10),
                                  Text(
                                    'Book verified freight in under a minute',
                                    style: AppTextStyles.display(
                                      size: 17.5,
                                      weight: FontWeight.w700,
                                      color: Colors.white,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(width: 10),
                            Container(
                              width: 42,
                              height: 42,
                              decoration: BoxDecoration(
                                color: const Color(0x24FFFFFF),
                                borderRadius: BorderRadius.circular(14),
                              ),
                              child: const Icon(
                                Icons.local_shipping_outlined,
                                color: Color(0xFFBAE6FD),
                                size: 22,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 14),
                        Material(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(12),
                          child: InkWell(
                            borderRadius: BorderRadius.circular(12),
                            onTap: () => Navigator.push(
                              context,
                              MaterialPageRoute(
                                builder: (_) => const CreateOrderPage(),
                              ),
                            ),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(vertical: 12),
                              child: Row(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  const Icon(
                                    Icons.add_circle_outline_rounded,
                                    size: 18,
                                    color: HciBrand.blue,
                                  ),
                                  const SizedBox(width: 8),
                                  Text(
                                    'Book New Shipment',
                                    style: AppTextStyles.display(
                                      size: 13.5,
                                      weight: FontWeight.w700,
                                      color: HciBrand.navy,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 14),

                  // ── Live 3-Column KPI Summary Row ──
                  BlocBuilder<OrderDetailCubit, OrderDetailState>(
                    builder: (context, state) {
                      if (state is! OrderDetailLoadedState) {
                        return const Row(
                          children: [
                            Expanded(child: ShimmerBox(height: 68)),
                            SizedBox(width: 10),
                            Expanded(child: ShimmerBox(height: 68)),
                            SizedBox(width: 10),
                            Expanded(child: ShimmerBox(height: 68)),
                          ],
                        );
                      }
                      final list = state.orderDetails;
                      final inTransit = _countStatus(
                        list,
                        (s) =>
                            s.contains('transit') ||
                            s.contains('accept') ||
                            s.contains('arrived') ||
                            s.contains('heading'),
                      );
                      final pending = _countStatus(
                        list,
                        (s) =>
                            s.contains('pending') ||
                            s.contains('fare_offered') ||
                            s.contains('waiting') ||
                            s.contains('offer'),
                      );
                      final delivered = _countStatus(
                        list,
                        (s) => s.contains('complet') || s.contains('deliver'),
                      );
                      return Row(
                        children: [
                          Expanded(
                            child: HciKpiTile(
                              tone: HciKpiTone.blue,
                              label: 'In Transit',
                              value: '$inTransit',
                              centered: true,
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: HciKpiTile(
                              tone: HciKpiTone.amber,
                              label: 'Quotes',
                              value: '$pending',
                              centered: true,
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: HciKpiTile(
                              tone: HciKpiTone.mint,
                              label: 'Delivered',
                              value: '$delivered',
                              centered: true,
                            ),
                          ),
                        ],
                      );
                    },
                  ),
                  const SizedBox(height: 18),

                  // ── Active Shipment Section matching HTML `shipper_home` ──
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        'Active Shipment',
                        style: AppTextStyles.display(
                          size: 13.5,
                          weight: FontWeight.w700,
                          color: p.textPrimary,
                        ),
                      ),
                      TextButton(
                        onPressed: () => Navigator.push(
                          context,
                          MaterialPageRoute(
                            builder: (_) => const ShipperOrderPage(),
                          ),
                        ),
                        child: Text(
                          'View all',
                          style: AppTextStyles.body(
                            size: 12,
                            weight: FontWeight.w700,
                            color: p.accent,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),

                  BlocBuilder<OrderDetailCubit, OrderDetailState>(
                    builder: (context, state) {
                      if (state is OrderDetailLoadedState) {
                        final orders = state.orderDetails;
                        if (orders.isEmpty) {
                          return HciCard(
                            padding: const EdgeInsets.symmetric(
                              vertical: 28,
                              horizontal: 16,
                            ),
                            child: Column(
                              children: [
                                Icon(
                                  Icons.inventory_2_outlined,
                                  size: 36,
                                  color: p.textMuted,
                                ),
                                const SizedBox(height: 8),
                                Text(
                                  'No Active Shipments',
                                  style: AppTextStyles.body(
                                    size: 13.5,
                                    weight: FontWeight.w600,
                                    color: p.textSecondary,
                                  ),
                                ),
                              ],
                            ),
                          );
                        }
                        final reversed = orders.reversed.toList();
                        final featured = reversed.firstWhere(
                          (o) {
                            final s = (o['status'] ?? '').toString().toLowerCase();
                            return s.contains('transit') ||
                                s.contains('heading') ||
                                s.contains('arrived') ||
                                s.contains('accept');
                          },
                          orElse: () => reversed.first,
                        );
                        final orderNo =
                            (featured['orderNo'] ?? featured['order_no'] ?? '').toString();
                        final statusStr = (featured['status'] ?? '').toString();
                        final statusLower = statusStr.toLowerCase();
                        final pickup = (featured['pickupComp'] ??
                                featured['pickupCity'] ??
                                featured['pickup_city'] ??
                                'Origin')
                            .toString();
                        final drop = (featured['dropComp'] ??
                                featured['dropCity'] ??
                                featured['drop_city'] ??
                                'Destination')
                            .toString();
                        final vehicle = (featured['vehicleType'] ??
                                featured['vehicle_type'] ??
                                'Vehicle')
                            .toString();
                        final weightVal = featured['weight']?.toString() ?? '';
                        final prog = _progressForOrder(featured);
                        final canLiveTrack = statusLower.contains('transit') ||
                            statusLower.contains('heading') ||
                            statusLower.contains('arrived') ||
                            statusLower.contains('accept');

                        return HciCard(
                          padding: const EdgeInsets.all(14),
                          onTap: () => Navigator.push(
                            context,
                            MaterialPageRoute(
                              builder: (_) => canLiveTrack
                                  ? OrderTrackingPage(orderStatusDetail: featured)
                                  : ShipperOrderDetailPage(orderDetails: featured),
                            ),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                children: [
                                  Text(
                                    '#TL-$orderNo',
                                    style: AppTextStyles.display(
                                      size: 12.5,
                                      weight: FontWeight.w800,
                                      color: p.textPrimary,
                                      tabular: true,
                                    ),
                                  ),
                                  HciStatusBadge.fromStatus(statusStr),
                                ],
                              ),
                              const SizedBox(height: 12),
                              HciRouteTimeline(pickup: pickup, dropoff: drop),
                              const SizedBox(height: 12),
                              Row(
                                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                children: [
                                  Expanded(
                                    child: Text(
                                      prog.stageLabel,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: AppTextStyles.body(
                                        size: 11,
                                        weight: FontWeight.w600,
                                        color: p.textMuted,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  Text(
                                    '${prog.percent}%',
                                    style: AppTextStyles.body(
                                      size: 11,
                                      weight: FontWeight.w700,
                                      color: HciBrand.mint,
                                      tabular: true,
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 5),
                              Container(
                                height: 6,
                                width: double.infinity,
                                decoration: BoxDecoration(
                                  color: p.chip,
                                  borderRadius: BorderRadius.circular(999),
                                ),
                                child: FractionallySizedBox(
                                  alignment: Alignment.centerLeft,
                                  widthFactor: (prog.percent / 100.0).clamp(0.05, 1.0),
                                  child: Container(
                                    decoration: BoxDecoration(
                                      borderRadius: BorderRadius.circular(999),
                                      gradient: const LinearGradient(
                                        colors: [HciBrand.blue, HciBrand.mint],
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                              const SizedBox(height: 11),
                              Container(
                                padding: const EdgeInsets.only(top: 10),
                                decoration: BoxDecoration(
                                  border: Border(top: BorderSide(color: p.border)),
                                ),
                                child: Row(
                                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                  children: [
                                    Expanded(
                                      child: Text(
                                        weightVal.isNotEmpty
                                            ? '$vehicle · $weightVal kg'
                                            : vehicle,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: AppTextStyles.body(
                                          size: 12,
                                          color: p.textSecondary,
                                          tabular: true,
                                        ),
                                      ),
                                    ),
                                    Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Text(
                                          canLiveTrack ? 'Track live' : 'View details',
                                          style: AppTextStyles.body(
                                            size: 12,
                                            weight: FontWeight.w700,
                                            color: p.accent,
                                          ),
                                        ),
                                        const SizedBox(width: 2),
                                        Icon(
                                          Icons.chevron_right_rounded,
                                          size: 16,
                                          color: p.accent,
                                        ),
                                      ],
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        );
                      }
                      return const OrderListSkeleton(
                        count: 2,
                        padding: EdgeInsets.zero,
                      );
                    },
                  ),
                  const SizedBox(height: 14),

                  // ── Quick Links Row matching HTML (Saved Sites + Brokers with live counts) ──
                  Row(
                    children: [
                      Expanded(
                        child: HciCard(
                          padding: const EdgeInsets.all(13),
                          onTap: () => Navigator.push(
                            context,
                            MaterialPageRoute(
                              builder: (_) => const SavedAddressesPage(),
                            ),
                          ),
                          child: Row(
                            children: [
                              Container(
                                width: 34,
                                height: 34,
                                decoration: BoxDecoration(
                                  color: p.accentSoft,
                                  borderRadius: BorderRadius.circular(10),
                                ),
                                child: Icon(
                                  Icons.bookmark_outline_rounded,
                                  size: 18,
                                  color: p.accent,
                                ),
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      'Saved Sites',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: AppTextStyles.display(
                                        size: 12.5,
                                        weight: FontWeight.w700,
                                        color: p.textPrimary,
                                      ),
                                    ),
                                    StreamBuilder<QuerySnapshot>(
                                      stream: _savedSitesStream ?? const Stream.empty(),
                                      builder: (context, s) {
                                        final count = s.data?.docs.length;
                                        return Text(
                                          count != null
                                              ? '$count warehouses'
                                              : 'Warehouses',
                                          style: AppTextStyles.body(
                                            size: 10.5,
                                            color: p.textMuted,
                                            tabular: true,
                                          ),
                                        );
                                      },
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: HciCard(
                          padding: const EdgeInsets.all(13),
                          onTap: () => Navigator.push(
                            context,
                            MaterialPageRoute(
                              builder: (_) => const BrokerListPage(),
                            ),
                          ),
                          child: Row(
                            children: [
                              Container(
                                width: 34,
                                height: 34,
                                decoration: BoxDecoration(
                                  color: HciBrand.mintSoft,
                                  borderRadius: BorderRadius.circular(10),
                                ),
                                child: const Icon(
                                  Icons.verified_user_outlined,
                                  size: 18,
                                  color: HciBrand.mintDark,
                                ),
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      'Brokers',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: AppTextStyles.display(
                                        size: 12.5,
                                        weight: FontWeight.w700,
                                        color: p.textPrimary,
                                      ),
                                    ),
                                    StreamBuilder<QuerySnapshot>(
                                      stream: _brokersStream ?? const Stream.empty(),
                                      builder: (context, bSnap) {
                                        int onlineCount = 0;
                                        if (bSnap.hasData) {
                                          for (final doc in bSnap.data!.docs) {
                                            final d = doc.data()
                                                as Map<String, dynamic>? ??
                                                {};
                                            final st = (d['status'] ?? 'active')
                                                .toString()
                                                .toLowerCase();
                                            if (st == 'blocked' ||
                                                st == 'suspended' ||
                                                st == 'deleted') {
                                              continue;
                                            }
                                            final av = (d['availability_status'] ??
                                                    d['status'] ??
                                                    'online')
                                                .toString()
                                                .toLowerCase();
                                            if (av != 'offline' &&
                                                d['is_online'] != false) {
                                              onlineCount++;
                                            }
                                          }
                                        }
                                        return Text(
                                          bSnap.hasData
                                              ? '$onlineCount online now'
                                              : 'Directory',
                                          style: AppTextStyles.body(
                                            size: 10.5,
                                            color: p.textMuted,
                                            tabular: true,
                                          ),
                                        );
                                      },
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
