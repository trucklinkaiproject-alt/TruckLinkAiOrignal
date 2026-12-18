import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:trucklinkai_orignal/Core/Constants/appColors.dart';
import 'package:trucklinkai_orignal/Core/Constants/app_text_styles.dart';
import 'package:trucklinkai_orignal/Core/Theme/appTheme.dart';
import 'package:trucklinkai_orignal/Core/Theme/driverThemeCubit.dart';
import 'package:trucklinkai_orignal/Core/Theme/hciTokens.dart';
import 'package:trucklinkai_orignal/Core/Widgets/hciComponents.dart';
import 'package:trucklinkai_orignal/Features/Driver%20Module/Pages/driverAnalyticsPage.dart';
import 'package:trucklinkai_orignal/Features/Driver%20Module/Pages/driverOrdersPage.dart';
import 'package:trucklinkai_orignal/Features/Driver%20Module/Pages/driverSettingsPage.dart';
import 'package:trucklinkai_orignal/Features/Driver%20Module/Pages/driverTruckDetailsPage.dart';
import 'package:trucklinkai_orignal/Features/Driver%20Module/Pages/findBrokerPage.dart';
import 'package:trucklinkai_orignal/Features/Driver%20Module/Services/driverLocationService.dart';
import 'package:trucklinkai_orignal/Features/Driver%20Module/bloc/driverBloc/driverCubit.dart';
import 'package:trucklinkai_orignal/Features/Driver%20Module/bloc/driverBloc/driverState.dart';
import 'package:trucklinkai_orignal/Features/Driver%20Module/bloc/driverLocationBloc/driverLocationCubit.dart';
import 'package:trucklinkai_orignal/Features/Driver%20Module/bloc/driverLocationBloc/driverLocationState.dart';
import 'package:trucklinkai_orignal/Features/Driver%20Module/bloc/driverOffersBloc/driverOffersCubit.dart';
import 'package:trucklinkai_orignal/Features/Driver%20Module/bloc/driverOffersBloc/driverOffersState.dart';
import 'package:trucklinkai_orignal/Features/User%20Module/Pages/brokerchatpage.dart';
import 'package:trucklinkai_orignal/Features/User%20Module/Pages/orderTrackingPage.dart';
import 'package:trucklinkai_orignal/Features/User%20Module/Pages/userChatInboxPage.dart';

class TransporterHomePage extends StatefulWidget {
  const TransporterHomePage({super.key});

  @override
  State<TransporterHomePage> createState() => _TransporterHomePageState();
}

class _TransporterHomePageState extends State<TransporterHomePage>
    with WidgetsBindingObserver {
  int _selectedIndex = 0;
  Stream<QuerySnapshot>? _chatStream;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    final String currentDriverUid = FirebaseAuth.instance.currentUser?.uid ?? '';
    if (currentDriverUid.isNotEmpty) {
      _chatStream = FirebaseFirestore.instance
          .collection("chats")
          .where("participants", arrayContains: currentDriverUid)
          .snapshots();
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      context.read<DriverThemeCubit>().loadTheme(uid: currentDriverUid);
      context.read<DriverCubit>().fetchDriverData();
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Persistent background presence & location tracking stay active even when
    // the app is minimized or navigated away; only sync UI when returning.
    if (state == AppLifecycleState.resumed) {
      context.read<DriverLocationCubit>().syncFromService();
    }
  }

  @override
  Widget build(BuildContext context) {
    final String currentDriverUid = FirebaseAuth.instance.currentUser?.uid ?? '';

    return DriverThemeScope(
      child: Builder(
        builder: (context) {
          return Scaffold(
            body: BlocListener<DriverCubit, DriverState>(
              listener: (context, state) {
                if (state is DriverLoadedState) {
                  final driver = state.driver;
                  if (!driver.isTruckDetailsComplete) {
                    Navigator.pushReplacement(
                      context,
                      MaterialPageRoute(
                        builder: (_) => const DriverTruckDetailsPage(isFirstLogin: true),
                      ),
                    );
                    return;
                  }
                  context.read<DriverLocationCubit>().seedFromDriver(
                        uid: driver.driverId,
                        brokerId: driver.brokerId,
                        isOnline: driver.isOnline,
                        manualOffline: driver.manualOffline,
                        trackingEnabled: driver.trackingEnabled,
                        availabilityStatus: driver.availabilityStatus,
                        latitude: driver.driverLatitude,
                        longitude: driver.driverLongitude,
                        currentAddress: driver.currentAddress,
                        lastUpdated: driver.lastLocationUpdate,
                      );
                }
              },
              child: IndexedStack(
                index: _selectedIndex,
                children: [
                  _buildHomeDashboard(context, currentDriverUid),
                  const DriverOrdersPage(),
                  const FindBrokerPage(),
                  const DriverAnalyticsPage(),
                  const DriverSettingsPage(),
                ],
              ),
            ),
            bottomNavigationBar: HciBottomNavBar(
              currentIndex: _selectedIndex,
              onTap: (index) => setState(() => _selectedIndex = index),
              items: const [
                HciNavItem(
                  icon: Icons.home_outlined,
                  activeIcon: Icons.home_rounded,
                  label: 'Home',
                ),
                HciNavItem(
                  icon: Icons.route_outlined,
                  activeIcon: Icons.route_rounded,
                  label: 'Trips',
                ),
                HciNavItem(
                  icon: Icons.apartment_outlined,
                  activeIcon: Icons.apartment_rounded,
                  label: 'Brokers',
                ),
                HciNavItem(
                  icon: Icons.bar_chart_outlined,
                  activeIcon: Icons.bar_chart_rounded,
                  label: 'Stats',
                ),
                HciNavItem(
                  icon: Icons.person_outline_rounded,
                  activeIcon: Icons.person_rounded,
                  label: 'Account',
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  Widget _buildHomeDashboard(BuildContext context, String currentDriverUid) {
    final p = HciModulePalette.of(context);
    return HciModuleCanvas(
      child: BlocBuilder<DriverCubit, DriverState>(
        builder: (context, state) {
          if (state is DriverLoadingState) {
            return Center(
              child: CircularProgressIndicator(
                color: p.accent,
              ),
            );
          }

          if (state is DriverErrorState) {
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(24.0),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.error_outline, size: 48, color: HciBrand.coral.withValues(alpha: 0.7)),
                    const SizedBox(height: 12),
                    Text(
                      "Error: ${state.errorMessage}",
                      textAlign: TextAlign.center,
                      style: AppTextStyles.body(color: HciBrand.coral, size: 14),
                    ),
                  ],
                ),
              ),
            );
          }

          if (state is DriverLoadedState) {
            final driver = state.driver;

            return BlocListener<DriverCubit, DriverState>(
              listenWhen: (previous, current) => current is DriverLoadedState,
              listener: (context, driverState) {
                if (driverState is DriverLoadedState) {
                  context.read<DriverOffersCubit>().listenToOffers(
                    driverId: driverState.driver.driverId,
                  );
                }
              },
              child: BlocConsumer<DriverOffersCubit, DriverOffersState>(
                listener: (context, offersState) {
                  if (offersState is DriverOffersActionSuccessState) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(
                        content: Text(offersState.message),
                        backgroundColor: p.accent,
                      ),
                    );
                  }
                  if (offersState is DriverOffersErrorState) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(
                        content: Text(offersState.errorMessage),
                        backgroundColor: HciBrand.coral,
                      ),
                    );
                  }
                },
                builder: (context, offersState) {
                  final activeRide = context.read<DriverOffersCubit>().activeRide;
                  final allOffers = offersState is DriverOffersLoadedState
                      ? offersState.offers
                      : const <Map<String, dynamic>>[];
                  final completedOffers = allOffers.where((o) {
                    final s = (o['status'] ?? '').toString().toLowerCase();
                    return s == 'completed' || s == 'delivered';
                  }).toList();
                  double totalEarned = 0;
                  for (final o in completedOffers) {
                    final f = o['fare'];
                    if (f is num) {
                      totalEarned += f.toDouble();
                    } else if (f != null) {
                      totalEarned +=
                          double.tryParse(f.toString().replaceAll(RegExp(r'[^0-9.]'), '')) ?? 0;
                    }
                  }
                  final bool isOnline = driver.isOnline;

                  return Column(
                    children: [
                      // -------- Clean HTML AppBar --------
                      HciAppBar(
                        title: driver.name.isNotEmpty ? driver.name : 'Driver hub',
                        showBack: false,
                        actions: [
                          StreamBuilder<QuerySnapshot>(
                            stream: _chatStream ?? const Stream.empty(),
                            builder: (context, chatSnap) {
                              int unread = 0;
                              if (chatSnap.hasData && chatSnap.data != null) {
                                for (final doc in chatSnap.data!.docs) {
                                  final d = doc.data() as Map<String, dynamic>;
                                  unread +=
                                      (d['unreadCount_$currentDriverUid'] as num?)?.toInt() ?? 0;
                                }
                              }
                              return Padding(
                                padding: const EdgeInsets.only(right: 6),
                                child: HciHeaderPill(
                                  onTap: () => Navigator.push(
                                    context,
                                    MaterialPageRoute(
                                      builder: (_) =>
                                          const UserChatInboxPage(isDriverMode: true),
                                    ),
                                  ),
                                  child: Stack(
                                    clipBehavior: Clip.none,
                                    children: [
                                      const Icon(
                                        Icons.chat_bubble_outline_rounded,
                                        color: Colors.white,
                                        size: 16,
                                      ),
                                      if (unread > 0)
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
                          if (activeRide != null)
                            const HciStatusBadge(
                              label: 'On Ride',
                              tone: HciBadgeTone.warn,
                              pulseDot: true,
                            )
                          else
                            HciStatusBadge(
                              label: isOnline ? 'GPS Active' : 'Offline',
                              tone: isOnline ? HciBadgeTone.ok : HciBadgeTone.neutral,
                              pulseDot: isOnline,
                            ),
                        ],
                      ),

                      Expanded(
                        child: SingleChildScrollView(
                          physics: const BouncingScrollPhysics(),
                          padding: const EdgeInsets.fromLTRB(16, 16, 16, 28),
                          child: HciResponsiveContainer(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                // Cab-ergonomic Online / Offline switch when not on active ride
                                if (activeRide == null) ...[
                                  HciCard(
                                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                                    child: Row(
                                      children: [
                                        Expanded(
                                          child: Column(
                                            crossAxisAlignment: CrossAxisAlignment.start,
                                            children: [
                                              Text(
                                                isOnline ? 'You are Online' : 'You are Offline',
                                                style: AppTextStyles.display(
                                                  size: 14.5,
                                                  weight: FontWeight.w800,
                                                  color: p.textPrimary,
                                                ),
                                              ),
                                              const SizedBox(height: 2),
                                              Text(
                                                isOnline
                                                    ? 'Visible to brokers · live GPS active'
                                                    : 'Go online to receive trip offers',
                                                style: AppTextStyles.body(
                                                  size: 12,
                                                  color: p.textSecondary,
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                        Switch.adaptive(
                                          value: isOnline,
                                          activeTrackColor: p.accent,
                                          onChanged: (_) async {
                                            final newStatus = isOnline ? 'offline' : 'online';
                                            final ok = await context
                                                .read<DriverCubit>()
                                                .updateDriverAvailability(newStatus);
                                            if (!ok && context.mounted && !isOnline) {
                                              final msg = DriverLocationService()
                                                  .currentSnapshot
                                                  .statusMessage;
                                              ScaffoldMessenger.of(context).showSnackBar(
                                                SnackBar(
                                                  content: Text(msg),
                                                  backgroundColor: Colors.orange.shade800,
                                                ),
                                              );
                                            }
                                          },
                                        ),
                                      ],
                                    ),
                                  ),
                                  const SizedBox(height: 14),
                                ],

                                // ── Dark Teal Hero Card / Active Ride matching HTML `driver_home` ──
                                if (activeRide != null) ...[
                                  _ActiveRideCard(
                                    ride: activeRide,
                                    driver: driver,
                                  ),
                                  const SizedBox(height: 14),
                                ] else ...[
                                  HciHeroCard(
                                    padding: const EdgeInsets.all(16),
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        Row(
                                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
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
                                              child: Text(
                                                isOnline ? 'READY FOR DISPATCH' : 'STANDBY',
                                                style: AppTextStyles.display(
                                                  size: 10,
                                                  weight: FontWeight.w700,
                                                  color: Colors.white,
                                                ),
                                              ),
                                            ),
                                            Text(
                                              driver.vehicleNumber ?? 'Plate N/A',
                                              style: AppTextStyles.display(
                                                size: 12.5,
                                                weight: FontWeight.w700,
                                                color: const Color(0xFF99F6E4),
                                                tabular: true,
                                              ),
                                            ),
                                          ],
                                        ),
                                        const SizedBox(height: 10),
                                        Text(
                                          '${driver.vehicleType ?? "Vehicle"} · ${isOnline ? "Receiving offers" : "Offline"}',
                                          style: AppTextStyles.display(
                                            size: 16.5,
                                            weight: FontWeight.w700,
                                            color: Colors.white,
                                          ),
                                        ),
                                        const SizedBox(height: 4),
                                        Text(
                                          state.brokerName != null && state.brokerName!.isNotEmpty
                                              ? 'Fleet Partner: ${state.brokerName}'
                                              : 'Connect with a verified broker to receive trip offers.',
                                          style: AppTextStyles.body(
                                            size: 12,
                                            color: const Color(0xD9E0F2FE),
                                          ),
                                        ),
                                        const SizedBox(height: 12),
                                        Material(
                                          color: HciBrand.mint,
                                          borderRadius: BorderRadius.circular(12),
                                          child: InkWell(
                                            borderRadius: BorderRadius.circular(12),
                                            onTap: () => setState(() => _selectedIndex = 1),
                                            child: Padding(
                                              padding: const EdgeInsets.symmetric(vertical: 11),
                                              child: Center(
                                                child: Text(
                                                  'Browse Trips & Offers',
                                                  style: AppTextStyles.display(
                                                    size: 13.5,
                                                    weight: FontWeight.w700,
                                                    color: Colors.white,
                                                  ),
                                                ),
                                              ),
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  const SizedBox(height: 14),
                                ],

                                // ── 2-Col KPI Row matching HTML `driver_home` ──
                                Row(
                                  children: [
                                    Expanded(
                                      child: HciKpiTile(
                                        tone: HciKpiTone.mint,
                                        label: 'Total earned',
                                        value: 'PKR ${totalEarned.toStringAsFixed(0)}',
                                      ),
                                    ),
                                    const SizedBox(width: 10),
                                    Expanded(
                                      child: HciKpiTile(
                                        tone: HciKpiTone.blue,
                                        label: 'Completed',
                                        value: '${completedOffers.length} trips',
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 16),

                                // ── Driver Identity & GPS Card (preserves DriverIdentityLocationSection tests) ──
                                if (activeRide == null) ...[
                                  _DriverProfileCard(
                                    driver: driver,
                                    locationStatus: state.locationStatus,
                                  ),
                                  const SizedBox(height: 18),

                                  Text(
                                    "Broker Network Status",
                                    style: AppTextStyles.display(
                                      size: 15,
                                      weight: FontWeight.w800,
                                      color: p.textPrimary,
                                    ),
                                  ),
                                  const SizedBox(height: 10),

                                  Builder(
                                    builder: (_) {
                                      switch (state.relationshipStatus) {
                                        case DriverBrokerRelationshipStatus.noBroker:
                                          return _NoBrokerStateWidget(
                                            isTruckDetailsComplete: driver.isTruckDetailsComplete,
                                            onFindBroker: () {
                                              Navigator.push(
                                                context,
                                                MaterialPageRoute(
                                                  builder: (_) => const FindBrokerPage(),
                                                ),
                                              );
                                            },
                                            onAddTruckDetails: () {
                                              Navigator.push(
                                                context,
                                                MaterialPageRoute(
                                                  builder: (_) => const DriverTruckDetailsPage(),
                                                ),
                                              );
                                            },
                                          );
                                        case DriverBrokerRelationshipStatus.requestPending:
                                          return _RequestPendingStateWidget(
                                            brokerId: state.targetBrokerId ?? "Pending",
                                            brokerName: state.targetBrokerName,
                                          );
                                        case DriverBrokerRelationshipStatus.requestRejected:
                                          return _RequestRejectedStateWidget(
                                            brokerName: state.targetBrokerName,
                                            onFindBroker: () {
                                              if (!driver.isTruckDetailsComplete) {
                                                ScaffoldMessenger.of(context).showSnackBar(
                                                  const SnackBar(
                                                    content: Text("Please complete your truck details before joining a Broker."),
                                                    backgroundColor: HciBrand.coral,
                                                  ),
                                                );
                                                Navigator.push(
                                                  context,
                                                  MaterialPageRoute(
                                                    builder: (_) => const DriverTruckDetailsPage(),
                                                  ),
                                                );
                                                return;
                                              }
                                              Navigator.push(
                                                context,
                                                MaterialPageRoute(
                                                  builder: (_) => const FindBrokerPage(),
                                                ),
                                              );
                                            },
                                          );
                                        case DriverBrokerRelationshipStatus.connected:
                                          return _ConnectedBrokerStateWidget(
                                            brokerId: driver.brokerId ?? state.targetBrokerId ?? "",
                                            brokerName: state.brokerName ?? state.targetBrokerName,
                                          );
                                      }
                                    },
                                  ),

                                  const SizedBox(height: 18),

                                  _IncomingRequestsSection(
                                    offers: offersState is DriverOffersLoadedState ? offersState.offers : [],
                                    driverId: driver.driverId,
                                  ),
                                ],
                              ],
                            ),
                          ),
                        ),
                      ),
                    ],
                  );
                },
              ),
            );
          }

          return Center(
            child: CircularProgressIndicator(
              color: p.accent,
            ),
          );
        },
      ),
    );
  }
}

// =====================================================================
// Active Ride Card (Displayed prominently on Driver Home after Accept)
// =====================================================================
class _ActiveRideCard extends StatelessWidget {
  final Map<String, dynamic> ride;
  final dynamic driver;

  const _ActiveRideCard({required this.ride, required this.driver});

  @override
  Widget build(BuildContext context) {
    final String orderNo = (ride['order_no'] ?? ride['order_id'] ?? '').toString();
    // ignore: unused_local_variable
    final String orderId = (ride['order_id'] ?? ride['orderNo'] ?? '').toString();
    final String brokerName = (ride['broker_name'] ?? 'Broker').toString();
    final String brokerId = (ride['broker_id'] ?? '').toString();
    final String pickupCity = (ride['pickup_city'] ?? 'Pickup City').toString();
    final String dropCity = (ride['drop_city'] ?? 'Drop City').toString();
    final String pickupComp = (ride['pickup_comp'] ?? '').toString();
    final String dropComp = (ride['drop_comp'] ?? '').toString();
    final String itemType = (ride['item_type'] ?? 'General Cargo').toString();
    final String weight = (ride['weight'] ?? 0).toString();
    final String fare = (ride['fare'] ?? '0').toString();
    final String rawStatus = (ride['status'] ?? 'accepted_by_driver').toString().toLowerCase();
    final String ridePhase = (ride['ride_phase'] ?? '').toString();

    final bool isAcceptedAwaitingStart = rawStatus == 'accepted_by_driver' || rawStatus == 'accepted';
    final bool isTracking = DriverLocationService().isRideTracking;

    String statusTitle = "RIDE ACCEPTED";
    Color statusColor = Appcolors.tertiaryGreen;
    if (rawStatus == 'in_transit' || rawStatus == 'in_progress') {
      if (ridePhase == 'at_pickup') {
        statusTitle = "ARRIVED AT PICKUP";
        statusColor = Colors.orange;
      } else if (ridePhase == 'heading_to_drop') {
        statusTitle = "IN TRANSIT TO DESTINATION";
        statusColor = Appcolors.primaryBlue;
      } else if (ridePhase == 'at_drop') {
        statusTitle = "ARRIVED AT DROP DESTINATION";
        statusColor = Colors.purple;
      } else {
        statusTitle = "IN TRANSIT TO PICKUP";
        statusColor = Appcolors.primaryBlue;
      }
    }

    return Container(
      width: double.infinity,
      decoration: BoxDecoration(
        color: Theme.of(context).cardColor,
        borderRadius: BorderRadius.circular(22),
        boxShadow: [
          BoxShadow(
            color: statusColor.withValues(alpha: 0.12),
            blurRadius: 18,
            offset: const Offset(0, 6),
          ),
        ],
        border: Border.all(
          color: statusColor.withValues(alpha: 0.35),
          width: 1.5,
        ),
      ),
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // -------- Top Row: Order # + Live Tag --------
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    "Active Ride #$orderNo",
                    style: TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w800,
                      color: Theme.of(context).colorScheme.onSurface,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    "PKR $fare • Broker: $brokerName",
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: Colors.grey[700],
                    ),
                  ),
                ],
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                decoration: BoxDecoration(
                  color: statusColor.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 7,
                      height: 7,
                      decoration: BoxDecoration(
                        color: statusColor,
                        shape: BoxShape.circle,
                      ),
                    ),
                    const SizedBox(width: 5),
                    Text(
                      statusTitle,
                      style: TextStyle(
                        fontSize: 10.5,
                        fontWeight: FontWeight.w800,
                        color: statusColor,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),

          const SizedBox(height: 16),
          Divider(height: 1, color: Colors.grey.withValues(alpha: 0.15)),
          const SizedBox(height: 14),

          // -------- Route Details --------
          Row(
            children: [
              Icon(Icons.circle, size: 12, color: Appcolors.tertiaryGreen),
              SizedBox(width: 8),
              Expanded(
                child: Text(
                  "Pickup: $pickupCity ${pickupComp.isNotEmpty ? '($pickupComp)' : ''}",
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w700,
                    color: Theme.of(context).colorScheme.onSurface,
                  ),
                ),
              ),
            ],
          ),
          Padding(
            padding: const EdgeInsets.only(left: 5),
            child: SizedBox(
              height: 14,
              child: VerticalDivider(thickness: 1.5, color: Colors.grey[300]),
            ),
          ),
          Row(
            children: [
              Icon(Icons.location_on, size: 14, color: Colors.redAccent),
              SizedBox(width: 8),
              Expanded(
                child: Text(
                  "Drop: $dropCity ${dropComp.isNotEmpty ? '($dropComp)' : ''}",
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w700,
                    color: Theme.of(context).colorScheme.onSurface,
                  ),
                ),
              ),
            ],
          ),

          const SizedBox(height: 14),

          // -------- Cargo Info Chips --------
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: AppTheme.nestedSurface(context),
              borderRadius: BorderRadius.circular(14),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceAround,
              children: [
                _infoChip(Icons.inventory_2_outlined, "Cargo", itemType),
                _infoChip(Icons.fitness_center_outlined, "Weight", "$weight kg"),
                _infoChip(
                  Icons.gps_fixed_rounded,
                  "GPS Tracking",
                  isTracking ? "Active" : (isAcceptedAwaitingStart ? "Ready" : "Active"),
                  color: isTracking ? Appcolors.tertiaryGreen : Colors.blue,
                ),
              ],
            ),
          ),

          const SizedBox(height: 18),

          // -------- Chat & Live Map Tracking Actions --------
          Row(
            children: [
              if (brokerId.isNotEmpty)
                Expanded(
                  child: HciSecondaryButton(
                    label: "Chat Broker",
                    icon: Icons.chat_bubble_outline_rounded,
                    height: 42,
                    onPressed: () {
                      final String driverUid = driver.driverId;
                      final String chatId = getDeterministicChatId(driverUid, brokerId);
                      Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (_) => BrokerChatPage(
                            chatId: chatId,
                            receiverId: brokerId,
                            receiverName: brokerName,
                            receiverRole: 'Broker',
                            orderId: orderNo,
                            isDriverMode: true,
                          ),
                        ),
                      );
                    },
                  ),
                ),
              if (brokerId.isNotEmpty) const SizedBox(width: 10),
              Expanded(
                child: SizedBox(
                  height: 44,
                  child: OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                      foregroundColor: Appcolors.primaryBlue,
                      side: BorderSide(color: Appcolors.primaryBlue.withValues(alpha: 0.3)),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(22),
                      ),
                    ),
                    onPressed: () {
                      Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (_) => OrderTrackingPage(orderStatusDetail: ride),
                        ),
                      );
                    },
                    icon: const Icon(Icons.map_outlined, size: 17),
                    label: const Text(
                      "Live Map",
                      style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
                    ),
                  ),
                ),
              ),
            ],
          ),

          const SizedBox(height: 14),

          // -------- Primary Flow Action Button --------
          if (isAcceptedAwaitingStart)
            SizedBox(
              width: double.infinity,
              height: 52,
              child: ElevatedButton.icon(
                style: ElevatedButton.styleFrom(
                  backgroundColor: Appcolors.primaryBlue,
                  elevation: 0,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(26),
                  ),
                ),
                onPressed: () {
                  context.read<DriverOffersCubit>().startRide(offer: ride);
                },
                icon: const Icon(Icons.play_arrow_rounded, color: Colors.white, size: 24),
                label: const Text(
                  "START RIDE",
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 0.5,
                    color: Colors.white,
                  ),
                ),
              ),
            )
          else if (ridePhase != 'heading_to_drop')
            Row(
              children: [
                Expanded(
                  child: SizedBox(
                    height: 50,
                    child: ElevatedButton.icon(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: Appcolors.tertiaryGreen,
                        elevation: 0,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(25),
                        ),
                      ),
                      onPressed: () {
                        context.read<DriverOffersCubit>().confirmCargoPickedUp(offer: ride);
                      },
                      icon: const Icon(Icons.inventory_rounded, color: Colors.white, size: 18),
                      label: const Text(
                        "Cargo Loaded",
                        style: TextStyle(
                          fontSize: 14.5,
                          fontWeight: FontWeight.w800,
                          color: Colors.white,
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: SizedBox(
                    height: 50,
                    child: ElevatedButton.icon(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFF1565C0),
                        elevation: 0,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(25),
                        ),
                      ),
                      onPressed: () {
                        _showCompleteDialog(context, ride);
                      },
                      icon: const Icon(Icons.check_circle_rounded, color: Colors.white, size: 18),
                      label: const Text(
                        "COMPLETE",
                        style: TextStyle(
                          fontSize: 14.5,
                          fontWeight: FontWeight.w800,
                          color: Colors.white,
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            )
          else
            SizedBox(
              width: double.infinity,
              height: 52,
              child: ElevatedButton.icon(
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF1565C0),
                  elevation: 0,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(26),
                  ),
                ),
                onPressed: () {
                  _showCompleteDialog(context, ride);
                },
                icon: const Icon(Icons.check_circle_rounded, color: Colors.white, size: 22),
                label: const Text(
                  "COMPLETE DELIVERY",
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 0.5,
                    color: Colors.white,
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  void _showCompleteDialog(BuildContext context, Map<String, dynamic> ride) {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        title: const Text(
          "Complete Delivery?",
          style: TextStyle(fontWeight: FontWeight.w800),
        ),
        content: const Text(
          "Are you sure you have completed the drop-off? This will finalize the shipment, stop GPS tracking, and notify both the broker and user.",
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text("Cancel"),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFF1565C0),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
            ),
            onPressed: () {
              Navigator.pop(ctx);
              context.read<DriverOffersCubit>().completeRide(offer: ride);
            },
            child: const Text("Confirm Complete", style: TextStyle(color: Colors.white)),
          ),
        ],
      ),
    );
  }

  Widget _infoChip(IconData icon, String title, String val, {Color? color}) {
    return Builder(
      builder: (context) => Column(
        children: [
          Icon(icon, size: 17, color: color ?? Colors.grey[700]),
          const SizedBox(height: 3),
          Text(
            title,
            style: TextStyle(fontSize: 10.5, color: Colors.grey[500]),
          ),
          Text(
            val,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w700,
              color: color ?? Theme.of(context).colorScheme.onSurface,
            ),
          ),
        ],
      ),
    );
  }
}

// =====================================================================
// Incoming Requests Section Widget (With Accept / Reject on Home Card)
// =====================================================================
class _IncomingRequestsSection extends StatelessWidget {
  final List<Map<String, dynamic>> offers;
  final String driverId;

  const _IncomingRequestsSection({required this.offers, required this.driverId});

  @override
  Widget build(BuildContext context) {
    final incomingList = offers.where((offer) {
      final status = (offer['status'] ?? 'pending').toString().toLowerCase();
      return status == 'pending' || status == 'driver_offer_sent' || status == 'incoming';
    }).toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(
              "Incoming Shipment Requests",
              style: TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w800,
                color: Theme.of(context).colorScheme.onSurface,
              ),
            ),
            if (incomingList.isNotEmpty)
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: Appcolors.tertiaryGreen.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(
                  "${incomingList.length} New",
                  style: const TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w800,
                    color: Appcolors.tertiaryGreen,
                  ),
                ),
              ),
          ],
        ),
        const SizedBox(height: 10),

        if (incomingList.isEmpty)
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(24),
            decoration: BoxDecoration(
              color: Theme.of(context).cardColor,
              borderRadius: BorderRadius.circular(18),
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
                Icon(Icons.inbox_outlined, size: 40, color: Colors.grey[400]),
                const SizedBox(height: 10),
                Text(
                  "No pending shipment requests",
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                    color: Colors.grey[700],
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  "When brokers assign shipments to you, they will appear here with Accept & Reject actions.",
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 12, color: Colors.grey[500]),
                ),
              ],
            ),
          )
        else
          ListView.separated(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            itemCount: incomingList.length,
            separatorBuilder: (_, _) => const SizedBox(height: 14),
            itemBuilder: (context, index) {
              final offer = incomingList[index];
              return _IncomingOfferCard(offer: offer);
            },
          ),
      ],
    );
  }
}

// =====================================================================
// Incoming Offer Card with full details + Direct Accept & Reject
// =====================================================================
class _IncomingOfferCard extends StatelessWidget {
  final Map<String, dynamic> offer;
  const _IncomingOfferCard({required this.offer});

  @override
  Widget build(BuildContext context) {
    final String orderNo = (offer['order_no'] ?? offer['order_id'] ?? '').toString();
    final String brokerName = (offer['broker_name'] ?? 'Broker').toString();
    final String pickupCity = (offer['pickup_city'] ?? 'N/A').toString();
    final String dropCity = (offer['drop_city'] ?? 'N/A').toString();
    final String itemType = (offer['item_type'] ?? 'Cargo').toString();
    final String weight = (offer['weight'] ?? 0).toString();
    final String vehicleType = (offer['vehicle_type'] ?? 'Truck').toString();
    final String fare = (offer['fare'] ?? '0').toString();
    final String date = (offer['date'] ?? 'Recent').toString();

    return Container(
      decoration: BoxDecoration(
        color: Theme.of(context).cardColor,
        borderRadius: BorderRadius.circular(18),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.05),
            blurRadius: 10,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Top Row
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                "Order #$orderNo",
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w800,
                  color: Theme.of(context).colorScheme.onSurface,
                ),
              ),
              Text(
                "PKR $fare",
                style: const TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.w900,
                  color: Appcolors.tertiaryGreen,
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            "Broker: $brokerName • $date",
            style: TextStyle(fontSize: 12, color: Colors.grey[600]),
          ),

          const SizedBox(height: 12),
          Divider(height: 1, color: Colors.grey.withValues(alpha: 0.15)),
          const SizedBox(height: 12),

          // Route (Responsive flexible layout to prevent RenderFlex overflow)
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              const Icon(Icons.circle, size: 10, color: Appcolors.tertiaryGreen),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  pickupCity,
                  style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              const Padding(
                padding: EdgeInsets.symmetric(horizontal: 6),
                child: Icon(Icons.arrow_forward, size: 14, color: Colors.grey),
              ),
              const Icon(Icons.location_on, size: 13, color: Colors.redAccent),
              const SizedBox(width: 4),
              Expanded(
                child: Text(
                  dropCity,
                  style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),

          const SizedBox(height: 10),

          // Item + Vehicle Spec
          Text(
            "$itemType • $weight kg • Required: $vehicleType",
            style: TextStyle(fontSize: 12, color: Colors.grey[700]),
          ),

          const SizedBox(height: 16),

          // Accept / Reject Actions on Card
          Row(
            children: [
              Expanded(
                child: SizedBox(
                  height: 44,
                  child: OutlinedButton(
                    style: OutlinedButton.styleFrom(
                      foregroundColor: Colors.red[700],
                      side: BorderSide(color: Colors.red.withValues(alpha: 0.35)),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(22),
                      ),
                    ),
                    onPressed: () {
                      context.read<DriverOffersCubit>().rejectOffer(offer: offer);
                    },
                    child: const Text(
                      "Reject",
                      style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: SizedBox(
                  height: 44,
                  child: ElevatedButton(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: Appcolors.tertiaryGreen,
                      elevation: 0,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(22),
                      ),
                    ),
                    onPressed: () {
                      context.read<DriverOffersCubit>().acceptOffer(offer: offer);
                    },
                    child: const Text(
                      "Accept",
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w800,
                        color: Colors.white,
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

// =====================================================================
// Driver Profile Card
// =====================================================================
class _DriverProfileCard extends StatelessWidget {
  final dynamic driver;
  final String? locationStatus;
  const _DriverProfileCard({required this.driver, this.locationStatus});

  @override
  Widget build(BuildContext context) {
    final p = HciModulePalette.of(context);
    final bool isComplete = driver.isTruckDetailsComplete;

    return HciCard(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              CircleAvatar(
                radius: 25,
                backgroundColor: p.accentSoft,
                child: Icon(
                  Icons.person_rounded,
                  color: p.accent,
                  size: 26,
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      driver.name.isNotEmpty ? driver.name : "Driver",
                      style: AppTextStyles.display(
                        size: 16,
                        weight: FontWeight.w800,
                        color: p.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      driver.email,
                      style: AppTextStyles.body(
                        size: 12,
                        color: p.textSecondary,
                      ),
                    ),
                    Text(
                      driver.phone,
                      style: AppTextStyles.body(
                        size: 12,
                        color: p.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Divider(height: 1, color: p.border),
          const SizedBox(height: 12),
          BlocBuilder<DriverLocationCubit, DriverLocationState>(
            builder: (context, locState) {
              final lat = locState.latitude ?? driver.driverLatitude;
              final lng = locState.longitude ?? driver.driverLongitude;
              final String gpsText = lat != null && lng != null
                  ? "${lat.toStringAsFixed(4)}, ${lng.toStringAsFixed(4)}"
                  : locState.statusMessage;
              return DriverIdentityLocationSection(
                driverId: driver.driverId?.toString() ?? '',
                gpsLocation: gpsText,
              );
            },
          ),
          const SizedBox(height: 10),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              _detailItem("Truck Number", driver.vehicleNumber ?? "Not specified"),
              _detailItem("Vehicle Type", driver.vehicleType ?? "Not specified"),
            ],
          ),
          BlocBuilder<DriverLocationCubit, DriverLocationState>(
            builder: (context, locState) {
              final address = (locState.currentAddress ?? driver.currentAddress ?? '').trim();
              final lat = locState.latitude ?? driver.driverLatitude;
              final lng = locState.longitude ?? driver.driverLongitude;
              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (address.isNotEmpty) ...[
                    const SizedBox(height: 10),
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                      decoration: BoxDecoration(
                        color: AppTheme.nestedSurface(context),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Row(
                        children: [
                          Icon(Icons.place_outlined, size: 15, color: Appcolors.primaryBlue),
                          SizedBox(width: 6),
                          Expanded(
                            child: Text(
                              address,
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                                color: Theme.of(context).colorScheme.onSurface,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Icon(
                        Icons.sync_rounded,
                        size: 13,
                        color: driver.isOffline ? Colors.grey : Appcolors.tertiaryGreen,
                      ),
                      const SizedBox(width: 5),
                      Expanded(
                        child: Text(
                          driver.isOffline && !DriverLocationService().isTracking
                              ? "Tracking paused while offline"
                              : locState.statusMessage,
                          style: TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w600,
                            color: (driver.isOffline && !DriverLocationService().isTracking)
                                ? Colors.grey[600]
                                : Appcolors.tertiaryGreen,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  SizedBox(
                    width: double.infinity,
                    child: OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                        foregroundColor: Appcolors.tertiaryGreen,
                        side: BorderSide(
                          color: Appcolors.tertiaryGreen.withValues(alpha: 0.45),
                        ),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                        padding: const EdgeInsets.symmetric(vertical: 10),
                      ),
                      onPressed: locState.isUpdating
                          ? null
                          : () async {
                              final ok = await context
                                  .read<DriverLocationCubit>()
                                  .refreshNow(forceAddressLookup: true);
                              if (context.mounted) {
                                final msg = context.read<DriverLocationCubit>().state.statusMessage;
                                ScaffoldMessenger.of(context).showSnackBar(
                                  SnackBar(
                                    content: Text(
                                      ok ? "Live GPS location & address refreshed." : msg,
                                    ),
                                    backgroundColor: ok ? Appcolors.tertiaryGreen : Colors.orange.shade800,
                                    duration: const Duration(seconds: 2),
                                  ),
                                );
                              }
                            },
                      icon: const Icon(Icons.my_location_rounded, size: 17),
                      label: Text(
                        lat != null && lng != null
                            ? "Refresh Live GPS Location"
                            : "Share Live GPS Location",
                        style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700),
                      ),
                    ),
                  ),
                ],
              );
            },
          ),
          if (!isComplete) ...[
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              decoration: BoxDecoration(
                color: Colors.amber.withValues(alpha: 0.15),
                borderRadius: BorderRadius.circular(10),
              ),
              child: const Row(
                children: [
                  Icon(Icons.warning_amber_rounded, size: 16, color: Colors.amber),
                  SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      "Truck details incomplete! Please complete your vehicle details.",
                      style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: Colors.amber),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _detailItem(String label, String value) {
    return DriverDetailItem(label: label, value: value);
  }
}

/// Responsive layout for Driver ID and GPS Location on the Driver Dashboard
/// profile card: places both columns side-by-side with explicit spacing and
/// non-truncated text wrapping on standard/wide widths, and stacks them
/// vertically on very narrow screens or high text scales so they never overlap.
class DriverIdentityLocationSection extends StatelessWidget {
  final String driverId;
  final String gpsLocation;

  const DriverIdentityLocationSection({
    super.key,
    required this.driverId,
    required this.gpsLocation,
  });

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final double textScale = MediaQuery.textScalerOf(context).scale(1.0);
        final double minSideBySideWidth = 280.0 * textScale.clamp(1.0, 1.4);
        final bool stackVertically = constraints.maxWidth < minSideBySideWidth;

        if (stackVertically) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              DriverDetailItem(label: "Driver ID", value: driverId),
              const SizedBox(height: 10),
              DriverDetailItem(label: "GPS Location", value: gpsLocation),
            ],
          );
        }

        return Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: DriverDetailItem(label: "Driver ID", value: driverId),
            ),
            const SizedBox(width: 16),
            Expanded(
              child: DriverDetailItem(
                label: "GPS Location",
                value: gpsLocation,
                crossAxisAlignment: CrossAxisAlignment.end,
                textAlign: TextAlign.right,
              ),
            ),
          ],
        );
      },
    );
  }
}

class DriverDetailItem extends StatelessWidget {
  final String label;
  final String value;
  final CrossAxisAlignment crossAxisAlignment;
  final TextAlign textAlign;

  const DriverDetailItem({
    super.key,
    required this.label,
    required this.value,
    this.crossAxisAlignment = CrossAxisAlignment.start,
    this.textAlign = TextAlign.start,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: crossAxisAlignment,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          label,
          textAlign: textAlign,
          softWrap: true,
          style: TextStyle(fontSize: 11.5, color: Colors.grey[500]),
        ),
        const SizedBox(height: 2),
        Text(
          value.isNotEmpty ? value : "N/A",
          textAlign: textAlign,
          softWrap: true,
          style: TextStyle(
            fontSize: 12.5,
            fontWeight: FontWeight.w700,
            color: Theme.of(context).colorScheme.onSurface,
          ),
        ),
      ],
    );
  }
}

// =====================================================================
// Broker Network Connection State Widgets
// =====================================================================
class _NoBrokerStateWidget extends StatelessWidget {
  final bool isTruckDetailsComplete;
  final VoidCallback onFindBroker;
  final VoidCallback onAddTruckDetails;

  const _NoBrokerStateWidget({
    required this.isTruckDetailsComplete,
    required this.onFindBroker,
    required this.onAddTruckDetails,
  });

  @override
  Widget build(BuildContext context) {
    final p = HciModulePalette.of(context);
    final Color toneColor = isTruckDetailsComplete ? HciBrand.amber : HciBrand.coral;
    return HciCard(
      padding: const EdgeInsets.all(18),
      borderColor: toneColor.withValues(alpha: 0.45),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 38,
                height: 38,
                decoration: BoxDecoration(
                  color: toneColor.withValues(alpha: 0.16),
                  shape: BoxShape.circle,
                ),
                child: Icon(
                  isTruckDetailsComplete ? Icons.warning_amber_rounded : Icons.local_shipping_outlined,
                  color: toneColor,
                  size: 22,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  isTruckDetailsComplete ? "No Connected Broker" : "Complete Your Truck Details",
                  style: AppTextStyles.display(
                    size: 15,
                    weight: FontWeight.w800,
                    color: p.textPrimary,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Text(
            isTruckDetailsComplete
                ? "You are currently not connected to any Broker network. Connect with a Broker to receive direct job assignments."
                : "Please complete your truck details before joining a Broker network.",
            style: AppTextStyles.body(
              size: 13,
              color: p.textSecondary,
              height: 1.4,
            ),
          ),
          const SizedBox(height: 16),
          HciPrimaryButton(
            label: isTruckDetailsComplete ? "Find a Broker" : "Add Truck Details",
            icon: isTruckDetailsComplete ? Icons.search_rounded : Icons.add_circle_outline,
            onPressed: isTruckDetailsComplete ? onFindBroker : onAddTruckDetails,
          ),
        ],
      ),
    );
  }
}

class _RequestPendingStateWidget extends StatelessWidget {
  final String brokerId;
  final String? brokerName;

  const _RequestPendingStateWidget({required this.brokerId, this.brokerName});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: Theme.of(context).cardColor,
        borderRadius: BorderRadius.circular(18),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.04),
            blurRadius: 10,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            decoration: BoxDecoration(
              color: Colors.amber.withValues(alpha: 0.15),
              borderRadius: BorderRadius.circular(20),
            ),
            child: const Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.access_time_rounded, color: Colors.amber, size: 16),
                SizedBox(width: 6),
                Text(
                  "Join Request Pending",
                  style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: Colors.amber),
                ),
              ],
            ),
          ),
          SizedBox(height: 14),
          Text(
            brokerName != null && brokerName!.isNotEmpty ? brokerName! : "Broker ($brokerId)",
            style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: Theme.of(context).colorScheme.onSurface),
          ),
          const SizedBox(height: 4),
          Text(
            "Waiting for broker approval before you can receive job dispatches.",
            style: TextStyle(fontSize: 12.5, color: Colors.grey[600]),
          ),
        ],
      ),
    );
  }
}

class _RequestRejectedStateWidget extends StatelessWidget {
  final String? brokerName;
  final VoidCallback onFindBroker;

  const _RequestRejectedStateWidget({this.brokerName, required this.onFindBroker});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: Theme.of(context).cardColor,
        borderRadius: BorderRadius.circular(18),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.04),
            blurRadius: 10,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            decoration: BoxDecoration(
              color: Colors.red.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(20),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.cancel_outlined, color: Colors.red[700], size: 16),
                const SizedBox(width: 6),
                Text(
                  "Request Rejected",
                  style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: Colors.red[700]),
                ),
              ],
            ),
          ),
          SizedBox(height: 14),
          Text(
            brokerName != null && brokerName!.isNotEmpty ? brokerName! : "Broker",
            style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: Theme.of(context).colorScheme.onSurface),
          ),
          const SizedBox(height: 14),
          SizedBox(
            width: double.infinity,
            height: 44,
            child: ElevatedButton.icon(
              style: ElevatedButton.styleFrom(
                backgroundColor: Appcolors.primaryBlue,
                elevation: 0,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
              ),
              onPressed: onFindBroker,
              icon: const Icon(Icons.search_rounded, color: Colors.white, size: 18),
              label: const Text(
                "Find Another Broker",
                style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: Colors.white),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _ConnectedBrokerStateWidget extends StatelessWidget {
  final String brokerId;
  final String? brokerName;

  const _ConnectedBrokerStateWidget({required this.brokerId, this.brokerName});

  @override
  Widget build(BuildContext context) {
    final p = HciModulePalette.of(context);
    return HciCard(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Row(
            children: [
              HciStatusBadge(
                label: "Connected to Broker",
                tone: HciBadgeTone.ok,
                icon: Icons.verified_rounded,
              ),
            ],
          ),
          const SizedBox(height: 12),
          Text(
            brokerName != null && brokerName!.isNotEmpty ? brokerName! : "Broker ($brokerId)",
            style: AppTextStyles.display(
              size: 16,
              weight: FontWeight.w800,
              color: p.textPrimary,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            "Authorized Partner • Receiving direct shipment requests",
            style: AppTextStyles.body(size: 12.5, color: p.textSecondary),
          ),
        ],
      ),
    );
  }
}
