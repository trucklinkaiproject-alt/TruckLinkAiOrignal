
import 'package:flutter/material.dart';
import 'package:trucklinkai_orignal/Core/Widgets/appSkeleton.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:trucklinkai_orignal/Core/Constants/appColors.dart';
import 'package:trucklinkai_orignal/Features/User%20Module/Pages/shipperOrderDetailPage.dart';
import 'package:trucklinkai_orignal/Features/User%20Module/Widgets/ordercontainer.dart';
import 'package:trucklinkai_orignal/Features/User%20Module/bloc/OrderDetailBloc/orderDetailState.dart';
import 'package:trucklinkai_orignal/Features/User%20Module/bloc/OrderDetailBloc/orderDetialCubit.dart';
import 'package:trucklinkai_orignal/Features/User%20Module/bloc/userBloc/usercubit.dart';

class ShipperOrderPage extends StatefulWidget {
  const ShipperOrderPage({super.key});

  @override
  State<ShipperOrderPage> createState() => _ShipperOrderPageState();
}

class _ShipperOrderPageState extends State<ShipperOrderPage>
    with SingleTickerProviderStateMixin {
  late TabController _tabController;
  late OrderDetailCubit _orderDetailCubit;

  final List<String?> _tabStatusFilters = [
    null,
    "accepted",
    "delivered",
    "cancelled",
  ];
  final List<String> _tabLabels = [
    "All",
    "In Transit",
    "Delivered",
    "Cancelled",
  ];

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: _tabLabels.length, vsync: this);
    _orderDetailCubit = OrderDetailCubit();

    _tabController.addListener(() {
      if (!_tabController.indexIsChanging) {
        _fetchForCurrentTab();
      }
    });

    _fetchForCurrentTab();
  }

  void _fetchForCurrentTab() {
    _orderDetailCubit.fetchOrderDetails(
      context.read<UserCubit>().userId,
      status: _tabStatusFilters[_tabController.index],
    );
  }

  @override
  void dispose() {
    _tabController.dispose();
    _orderDetailCubit.close();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return BlocProvider.value(
      value: _orderDetailCubit,
      child: Scaffold(
        backgroundColor: theme.scaffoldBackgroundColor,
        appBar: _buildAppBar(context),
        body: Column(
          children: [
            const SizedBox(height: 12),
            _buildTabBar(),
            const SizedBox(height: 12),
            Expanded(
              child: TabBarView(
                controller: _tabController,
                children: List.generate(_tabLabels.length, (index) {
                  return _buildOrderListForTab();
                }),
              ),
            ),
          ],
        ),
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
      surfaceTintColor: theme.appBarTheme.backgroundColor ?? theme.cardColor,
      title: Text(
        "Order History",
        style: TextStyle(
          color: theme.colorScheme.onSurface,
          fontWeight: FontWeight.w700,
          fontSize: 18,
        ),
      ),
      centerTitle: false,
    );
  }

  Widget _buildTabBar() {
    final theme = Theme.of(context);
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 10),
      padding: const EdgeInsets.all(1),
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
        indicator: BoxDecoration(
          color: Appcolors.primaryBlue,
          borderRadius: BorderRadius.circular(30),
          boxShadow: [
            BoxShadow(
              color: Appcolors.primaryBlue.withValues(alpha: 0.3),
              blurRadius: 6,
              offset: const Offset(0, 2),
            ),
          ],
        ),
        indicatorSize: TabBarIndicatorSize.tab,
        labelColor: Colors.white,
        unselectedLabelColor: theme.colorScheme.onSurfaceVariant,
        labelStyle: const TextStyle(fontWeight: FontWeight.w600, fontSize: 12),
        unselectedLabelStyle: const TextStyle(
          fontWeight: FontWeight.w500,
          fontSize: 10,
        ),
        dividerColor: Colors.transparent,
        splashBorderRadius: BorderRadius.circular(30),
        tabs: _tabLabels.map((label) => Tab(text: label)).toList(),
      ),
    );
  }

  Widget _buildOrderListForTab() {
    return BlocBuilder<OrderDetailCubit, OrderDetailState>(
      builder: (context, state) {
        if (state is OrderDetailLoadingState) {
          return _buildLoadingState();
        }

        if (state is OrderDetailErrorState) {
          return _buildErrorState(state.error);
        }

        if (state is OrderDetailLoadedState) {
          final orders = state.orderDetails;

          if (orders.isEmpty) {
            return _buildEmptyState();
          }

          return RefreshIndicator(
            color: Colors.blue.shade600,
            onRefresh: () async => _fetchForCurrentTab(),
            child: ListView.builder(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
              itemCount: orders.length,
              itemBuilder: (context, index) {
                final reversedIndex = orders.length - 1 - index;
                return OrderCard(order: orders[reversedIndex]);
              },
            ),
          );
        }

        return const SizedBox.shrink();
      },
    );
  }

  Widget _buildLoadingState() {
    return const OrderListSkeleton(count: 5);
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
              "Couldn't load your orders",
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
              onPressed: _fetchForCurrentTab,
              icon: const Icon(Icons.refresh, size: 18),
              label: const Text("Retry"),
              style: ElevatedButton.styleFrom(
                backgroundColor: Colors.blue.shade600,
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

  Widget _buildEmptyState() {
    final currentLabel = _tabLabels[_tabController.index];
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
                      color: Colors.blue.withValues(alpha: 0.08),
                      shape: BoxShape.circle,
                    ),
                    child: Icon(
                      Icons.inventory_2_outlined,
                      size: 40,
                      color: Colors.blue.shade300,
                    ),
                  ),
                  SizedBox(height: 16),
                  Text(
                    currentLabel == "All"
                        ? "No orders yet"
                        : "No $currentLabel orders",
                    style: TextStyle(
                      fontWeight: FontWeight.w600,
                      fontSize: 15,
                      color: Theme.of(context).colorScheme.onSurface,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    "Your orders will show up here",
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

class OrderCard extends StatelessWidget {
  final Map<String, dynamic> order;

  const OrderCard({super.key, required this.order});

  @override
  Widget build(BuildContext context) {
    return OrderContainer(
      onTap: () => Navigator.push(
        context,
        MaterialPageRoute(
          builder: (context) => ShipperOrderDetailPage(orderDetails: order,),
        ),
      ),
      orderNumber: order["orderNo"] ?? "",
      pickupLocation: order["pickupCity"] ?? "",
      dropLocation: order["dropCity"] ?? "",
      date: order["date"] ?? "not specified",
      status: order["status"] ?? "",
    );
  }
}
