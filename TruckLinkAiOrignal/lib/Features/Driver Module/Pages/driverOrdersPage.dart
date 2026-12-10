import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:trucklinkai_orignal/Core/Widgets/appSkeleton.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:trucklinkai_orignal/Core/Constants/appColors.dart';
import 'package:trucklinkai_orignal/Features/Driver%20Module/Pages/driverOfferDetailPage.dart';
import 'package:trucklinkai_orignal/Features/Driver%20Module/bloc/driverBloc/driverCubit.dart';
import 'package:trucklinkai_orignal/Features/Driver%20Module/bloc/driverBloc/driverState.dart';
import 'package:trucklinkai_orignal/Features/Driver%20Module/bloc/driverOffersBloc/driverOffersCubit.dart';
import 'package:trucklinkai_orignal/Features/Driver%20Module/bloc/driverOffersBloc/driverOffersState.dart';
import 'package:trucklinkai_orignal/Features/User%20Module/Widgets/ordercontainer.dart';

class DriverOrdersPage extends StatefulWidget {
  const DriverOrdersPage({super.key});

  @override
  State<DriverOrdersPage> createState() => _DriverOrdersPageState();
}

class _DriverOrdersPageState extends State<DriverOrdersPage>
    with SingleTickerProviderStateMixin {
  late TabController _tabController;

  final List<String> _tabLabels = [
    "Pending",
    "Accepted",
    "In Transit",
    "Completed",
    "Cancelled",
  ];

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: _tabLabels.length, vsync: this);

    WidgetsBinding.instance.addPostFrameCallback((_) {
      _loadDriverOffers();
    });
  }

  void _loadDriverOffers() {
    final authUid = FirebaseAuth.instance.currentUser?.uid ?? '';
    final driverState = context.read<DriverCubit>().state;
    final stateUid =
        driverState is DriverLoadedState ? driverState.driver.driverId : '';
    final effectiveUid = authUid.isNotEmpty ? authUid : stateUid;
    if (effectiveUid.isNotEmpty) {
      context.read<DriverOffersCubit>().listenToOffers(driverId: effectiveUid);
    }
  }

  @override
  void dispose() {
    _tabController.dispose();
    super.dispose();
  }

  List<Map<String, dynamic>> _filterOffers(
    List<Map<String, dynamic>> allOffers,
    String category,
  ) {
    // Deduplicate by order_id / id so no order appears twice
    final seen = <String>{};
    final uniqueOffers = <Map<String, dynamic>>[];
    for (final offer in allOffers) {
      final key = (offer['order_id'] ?? offer['orderId'] ?? offer['id'] ?? '').toString();
      if (key.isEmpty || seen.add(key)) {
        uniqueOffers.add(offer);
      }
    }

    switch (category) {
      case 'Pending':
        return uniqueOffers.where((offer) {
          final status = (offer['status'] ?? 'pending').toString().toLowerCase();
          return status == 'pending' ||
              status == 'driver_offer_sent' ||
              status == 'incoming';
        }).toList();
      case 'Accepted':
        return uniqueOffers.where((offer) {
          final status = (offer['status'] ?? '').toString().toLowerCase();
          return status == 'accepted_by_driver' || status == 'accepted';
        }).toList();
      case 'In Transit':
        return uniqueOffers.where((offer) {
          final status = (offer['status'] ?? '').toString().toLowerCase();
          return status == 'in_transit' ||
              status == 'in_progress' ||
              status == 'arrived_at_pickup' ||
              status == 'heading_to_drop';
        }).toList();
      case 'Completed':
        return uniqueOffers.where((offer) {
          final status = (offer['status'] ?? '').toString().toLowerCase();
          return status == 'completed' || status == 'delivered';
        }).toList();
      case 'Cancelled':
        return uniqueOffers.where((offer) {
          final status = (offer['status'] ?? '').toString().toLowerCase();
          return status == 'rejected_by_driver' ||
              status == 'cancelled' ||
              status == 'rejected';
        }).toList();
      default:
        return uniqueOffers;
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Theme.of(context).scaffoldBackgroundColor,
      appBar: _buildAppBar(context),
      body: LayoutBuilder(
        builder: (context, constraints) {
          final width = constraints.maxWidth;
          final bool isMobile = width < 600;
          final double horizontalPadding = isMobile ? 16 : width * 0.10;

          return Column(
            children: [
              const SizedBox(height: 14),
              Padding(
                padding: EdgeInsets.symmetric(horizontal: horizontalPadding),
                child: _buildTabBar(),
              ),
              const SizedBox(height: 14),
              Expanded(
                child: TabBarView(
                  controller: _tabController,
                  children: _tabLabels
                      .map((label) => _buildOrdersTab(label, horizontalPadding))
                      .toList(),
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  PreferredSizeWidget _buildAppBar(BuildContext context) {
    final theme = Theme.of(context);
    return AppBar(
      backgroundColor: theme.appBarTheme.backgroundColor ?? theme.cardColor,
      automaticallyImplyLeading: false,
      elevation: 0.5,
      shadowColor: Colors.black.withValues(alpha: 0.05),
      surfaceTintColor: theme.appBarTheme.surfaceTintColor ?? theme.cardColor,
      title: Text(
        "My Orders",
        style: TextStyle(
          color: theme.colorScheme.onSurface,
          fontWeight: FontWeight.w800,
          fontSize: 19,
        ),
      ),
      centerTitle: true,
      actions: [
        IconButton(
          icon: Icon(Icons.refresh_rounded, color: theme.colorScheme.onSurface),
          onPressed: _loadDriverOffers,
        ),
        SizedBox(width: 4),
      ],
    );
  }

  /// Scrollable status tabs with live counts. Each count uses the same
  /// [_filterOffers] rules (and de-duplication) as the tab's own list.
  Widget _buildTabBar() {
    return BlocBuilder<DriverOffersCubit, DriverOffersState>(
      builder: (context, state) {
        List<int>? counts;
        if (state is DriverOffersLoadedState) {
          counts = _tabLabels
              .map((label) => _filterOffers(state.offers, label).length)
              .toList();
        }
        return _buildTabBarWithCounts(counts);
      },
    );
  }

  static const TextStyle _tabLabelStyle = TextStyle(fontWeight: FontWeight.w700, fontSize: 12.5);
  static const double _tabHorizontalPadding = 14;

  /// Width-driven tab layout (not device-type driven):
  ///  1. Every tab fits at the widest label's width → fixed, evenly
  ///     distributed tabs spanning the full content width.
  ///  2. Tabs fit only at their natural widths → natural widths, centered.
  ///  3. Otherwise → natural widths, horizontally scrollable from the start.
  Widget _buildTabBarWithCounts(List<int>? counts) {
    final labels = List.generate(
      _tabLabels.length,
      (i) => counts == null ? _tabLabels[i] : "${_tabLabels[i]} (${counts[i]})",
    );
    return LayoutBuilder(
      builder: (context, constraints) {
        const double containerPadding = 3;
        final double available = constraints.maxWidth - containerPadding * 2;
        final textScaler = MediaQuery.textScalerOf(context);
        double widest = 0;
        double natural = 0;
        for (final label in labels) {
          final painter = TextPainter(
            text: TextSpan(text: label, style: _tabLabelStyle),
            textDirection: TextDirection.ltr,
            textScaler: textScaler,
            maxLines: 1,
          )..layout();
          if (painter.width > widest) widest = painter.width;
          natural += painter.width + _tabHorizontalPadding * 2;
        }
        final double neededForEven = (widest + _tabHorizontalPadding * 2) * labels.length;
        final bool fitsEvenly = available.isFinite && neededForEven <= available;
        final bool fitsNaturally = available.isFinite && natural <= available;
        return _buildTabBarContainer(
          labels,
          scrollable: !fitsEvenly,
          alignment: fitsEvenly
              ? TabAlignment.fill
              : (fitsNaturally ? TabAlignment.center : TabAlignment.start),
        );
      },
    );
  }

  Widget _buildTabBarContainer(
    List<String> labels, {
    required bool scrollable,
    required TabAlignment alignment,
  }) {
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: theme.cardColor,
        borderRadius: BorderRadius.circular(30),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.04),
            blurRadius: 6,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: TabBar(
        controller: _tabController,
        isScrollable: scrollable,
        tabAlignment: alignment,
        labelPadding: const EdgeInsets.symmetric(horizontal: _tabHorizontalPadding),
        indicator: BoxDecoration(
          color: Appcolors.tertiaryGreen,
          borderRadius: BorderRadius.circular(30),
          boxShadow: [
            BoxShadow(
              color: Appcolors.tertiaryGreen.withValues(alpha: 0.3),
              blurRadius: 6,
              offset: const Offset(0, 2),
            ),
          ],
        ),
        indicatorSize: TabBarIndicatorSize.tab,
        labelColor: Colors.white,
        unselectedLabelColor: theme.colorScheme.onSurfaceVariant,
        labelStyle: _tabLabelStyle,
        unselectedLabelStyle: const TextStyle(
          fontWeight: FontWeight.w600,
          fontSize: 12.5,
        ),
        dividerColor: Colors.transparent,
        splashBorderRadius: BorderRadius.circular(30),
        tabs: labels
            .map((label) => Tab(
                  height: 38,
                  child: Text(label, maxLines: 1, softWrap: false, overflow: TextOverflow.visible),
                ))
            .toList(),
      ),
    );
  }

  Widget _buildOrdersTab(String category, double horizontalPadding) {
    return BlocBuilder<DriverOffersCubit, DriverOffersState>(
      builder: (context, state) {
        if (state is DriverOffersLoadingState) {
          return OrderListSkeleton(
            count: 5,
            padding: EdgeInsets.symmetric(
              horizontal: horizontalPadding,
              vertical: 4,
            ),
          );
        }

        if (state is DriverOffersErrorState) {
          return _buildErrorState(state.errorMessage);
        }

        final offers = state is DriverOffersLoadedState
            ? state.offers
            : context.read<DriverOffersCubit>().currentOffers;

        final filtered = _filterOffers(offers, category);

        if (filtered.isEmpty) {
          return _buildEmptyState(category);
        }

        return RefreshIndicator(
          color: Appcolors.tertiaryGreen,
          onRefresh: () async => _loadDriverOffers(),
          child: ListView.builder(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: EdgeInsets.symmetric(
              horizontal: horizontalPadding,
              vertical: 4,
            ),
            itemCount: filtered.length,
            itemBuilder: (context, index) {
              final reversedIndex = filtered.length - 1 - index;
              final offer = filtered[reversedIndex];
              return _buildOrderCard(offer);
            },
          ),
        );
      },
    );
  }

  Widget _buildOrderCard(Map<String, dynamic> offer) {
    final String orderNo = (offer["order_no"] ?? offer["orderNo"] ?? offer["order_id"] ?? offer["orderId"] ?? "").toString();
    final String pickup = (offer["pickup_city"] ?? offer["pickupCity"] ?? "N/A").toString();
    final String drop = (offer["drop_city"] ?? offer["dropCity"] ?? "N/A").toString();
    final String date = (offer["date"] ?? offer["created_at"] ?? "Recent").toString();
    final String rawStatus = (offer["status"] ?? "pending").toString().toLowerCase();

    String displayStatus = "Pending";
    if (rawStatus == 'accepted_by_driver' || rawStatus == 'accepted') {
      displayStatus = "Accepted";
    } else if (rawStatus == 'in_transit' || rawStatus == 'in_progress' || rawStatus == 'arrived_at_pickup' || rawStatus == 'heading_to_drop') {
      displayStatus = "In Transit";
    } else if (rawStatus == 'completed' || rawStatus == 'delivered') {
      displayStatus = "Delivered";
    } else if (rawStatus == 'rejected_by_driver' || rawStatus == 'cancelled' || rawStatus == 'rejected') {
      displayStatus = "Cancelled";
    }

    return OrderContainer(
      onTap: () {
        Navigator.push(
          context,
          MaterialPageRoute(
            builder: (_) => DriverOfferDetailPage(offer: offer),
          ),
        );
      },
      orderNumber: orderNo,
      pickupLocation: pickup,
      dropLocation: drop,
      date: date,
      status: displayStatus,
    );
  }

  Widget _buildErrorState(String error) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.error_outline_rounded,
              size: 48,
              color: Colors.red.shade300,
            ),
            SizedBox(height: 12),
            Text(
              "Couldn't load driver orders",
              style: TextStyle(
                fontWeight: FontWeight.w600,
                fontSize: 15,
                color: Theme.of(context).colorScheme.onSurface,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              error,
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 12, color: Colors.grey.shade600),
            ),
            const SizedBox(height: 16),
            ElevatedButton.icon(
              onPressed: () {
                final driverState = context.read<DriverCubit>().state;
                if (driverState is DriverLoadedState) {
                  context.read<DriverOffersCubit>().listenToOffers(
                    driverId: driverState.driver.driverId,
                  );
                }
              },
              icon: const Icon(Icons.refresh, size: 18),
              label: const Text("Retry"),
              style: ElevatedButton.styleFrom(
                backgroundColor: Appcolors.tertiaryGreen,
                foregroundColor: Colors.white,
                elevation: 0,
                padding: const EdgeInsets.symmetric(
                  horizontal: 20,
                  vertical: 10,
                ),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(24),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildEmptyState(String category) {
    return LayoutBuilder(
      builder: (context, constraints) {
        return SingleChildScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          child: ConstrainedBox(
            constraints: BoxConstraints(minHeight: constraints.maxHeight),
            child: Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    padding: const EdgeInsets.all(20),
                    decoration: BoxDecoration(
                      color: Appcolors.tertiaryGreen.withValues(alpha: 0.08),
                      shape: BoxShape.circle,
                    ),
                    child: const Icon(
                      Icons.inventory_2_outlined,
                      size: 40,
                      color: Appcolors.tertiaryGreen,
                    ),
                  ),
                  SizedBox(height: 16),
                  Text(
                    "No $category orders",
                    style: TextStyle(
                      fontWeight: FontWeight.w600,
                      fontSize: 15,
                      color: Theme.of(context).colorScheme.onSurface,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    "Your $category orders will appear here",
                    style: TextStyle(fontSize: 12, color: Colors.grey.shade500),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}
