import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:trucklinkai_orignal/Core/Constants/app_text_styles.dart';
import 'package:trucklinkai_orignal/Core/Theme/hciTokens.dart';
import 'package:trucklinkai_orignal/Core/Widgets/appSkeleton.dart';
import 'package:trucklinkai_orignal/Core/Widgets/hciComponents.dart';
import 'package:trucklinkai_orignal/Features/User%20Module/Pages/createorderpage.dart';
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
  int _selectedIdx = 0;

  final List<String?> _tabStatusFilters = [
    null,
    'accepted',
    'completed',
    'cancelled',
  ];
  final List<String> _tabLabels = [
    'All',
    'In Transit',
    'Completed',
    'Cancelled',
  ];

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: _tabLabels.length, vsync: this);
    _orderDetailCubit = OrderDetailCubit();
    _tabController.addListener(() {
      if (!_tabController.indexIsChanging) {
        if (_selectedIdx != _tabController.index) {
          setState(() => _selectedIdx = _tabController.index);
        }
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
    final p = HciModulePalette.of(context);
    return BlocProvider.value(
      value: _orderDetailCubit,
      child: Scaffold(
        appBar: HciAppBar(
          title: 'My orders',
          showBack: Navigator.of(context).canPop(),
          actions: [
            HciHeaderPill(
              onTap: () => Navigator.push(
                context,
                MaterialPageRoute(builder: (_) => const CreateOrderPage()),
              ),
              child: const Text('+ New'),
            ),
          ],
        ),
        body: HciModuleCanvas(
          child: Column(
            children: [
              Container(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 10),
                decoration: BoxDecoration(
                  color: p.surface,
                  border: Border(bottom: BorderSide(color: p.border)),
                ),
                child: HciResponsiveContainer(
                  child: HciSegmentedTabs(
                    tabs: _tabLabels,
                    selectedIndex: _selectedIdx,
                    onChanged: (idx) {
                      setState(() => _selectedIdx = idx);
                      _tabController.animateTo(idx);
                    },
                  ),
                ),
              ),
              Expanded(
                child: TabBarView(
                  controller: _tabController,
                  children: List.generate(
                    _tabLabels.length,
                    (_) => _buildOrderListForTab(),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildOrderListForTab() {
    return BlocBuilder<OrderDetailCubit, OrderDetailState>(
      builder: (context, state) {
        if (state is OrderDetailLoadingState) {
          return const Padding(
            padding: EdgeInsets.all(16),
            child: OrderListSkeleton(count: 4),
          );
        }
        if (state is OrderDetailErrorState) {
          return _buildErrorState(state.error);
        }
        if (state is OrderDetailLoadedState) {
          final orders = state.orderDetails;
          if (orders.isEmpty) return _buildEmptyState();

          return RefreshIndicator(
            color: HciModulePalette.of(context).primaryAction,
            onRefresh: () async => _fetchForCurrentTab(),
            child: ListView.builder(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
              itemCount: orders.length,
              itemBuilder: (context, index) {
                final reversedIndex = orders.length - 1 - index;
                return HciResponsiveContainer(
                  child: OrderCard(order: orders[reversedIndex]),
                );
              },
            ),
          );
        }
        return const SizedBox.shrink();
      },
    );
  }

  Widget _buildErrorState(String error) {
    final p = HciModulePalette.of(context);
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 28),
        child: HciCard(
          padding: const EdgeInsets.all(22),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(
                Icons.error_outline_rounded,
                size: 42,
                color: HciBrand.coral,
              ),
              const SizedBox(height: 10),
              Text(
                "Couldn't load your orders",
                style: AppTextStyles.display(
                  size: 15,
                  weight: FontWeight.w700,
                  color: p.textPrimary,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                error,
                textAlign: TextAlign.center,
                style: AppTextStyles.body(size: 12, color: p.textSecondary),
              ),
              const SizedBox(height: 16),
              HciPrimaryButton(
                label: 'Retry',
                icon: Icons.refresh_rounded,
                fullWidth: false,
                onPressed: _fetchForCurrentTab,
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildEmptyState() {
    final p = HciModulePalette.of(context);
    final currentLabel = _tabLabels[_tabController.index];
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: HciCard(
          padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 30),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: p.accentSoft,
                  borderRadius: BorderRadius.circular(16),
                ),
                child: Icon(
                  Icons.inventory_2_outlined,
                  size: 32,
                  color: p.accent,
                ),
              ),
              const SizedBox(height: 14),
              Text(
                currentLabel == 'All'
                    ? 'No orders yet'
                    : 'No $currentLabel orders',
                style: AppTextStyles.display(
                  size: 15,
                  weight: FontWeight.w700,
                  color: p.textPrimary,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                'Your orders will show up here',
                style: AppTextStyles.body(size: 12.5, color: p.textMuted),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class OrderCard extends StatelessWidget {
  final Map<String, dynamic> order;

  const OrderCard({super.key, required this.order});

  @override
  Widget build(BuildContext context) {
    final vehicle =
        (order['vehicleType'] ?? order['vehicle_type'] ?? '').toString().trim();
    final cargo =
        (order['itemType'] ?? order['item_type'] ?? '').toString().trim();
    final rawFare = order['customer_fare'] ??
        order['customerFare'] ??
        order['accepted_fare'] ??
        order['quoteAmount'] ??
        order['brokerOffer'] ??
        order['fare'];
    final num? parsedFare = rawFare is num
        ? rawFare
        : num.tryParse((rawFare ?? '').toString().replaceAll(RegExp(r'[^0-9.]'), ''));
    final String? fareStr =
        (parsedFare != null && parsedFare > 0) ? 'PKR ${parsedFare.toStringAsFixed(0)}' : null;

    return OrderContainer(
      onTap: () => Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) => ShipperOrderDetailPage(orderDetails: order),
        ),
      ),
      orderNumber: (order['orderNo'] ?? order['order_no'] ?? '').toString(),
      pickupLocation: (order['pickupCity'] ?? order['pickup_city'] ?? '').toString(),
      dropLocation: (order['dropCity'] ?? order['drop_city'] ?? '').toString(),
      date: (order['date'] ?? 'not specified').toString(),
      status: (order['status'] ?? '').toString(),
      vehicleType: vehicle.isNotEmpty ? vehicle : null,
      cargoType: cargo.isNotEmpty ? cargo : null,
      fare: fareStr,
    );
  }
}
