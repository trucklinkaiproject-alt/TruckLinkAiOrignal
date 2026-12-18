
import 'package:flutter/material.dart';
import 'package:trucklinkai_orignal/Core/Constants/app_text_styles.dart';
import 'package:trucklinkai_orignal/Core/Theme/hciTokens.dart';
import 'package:trucklinkai_orignal/Core/Widgets/appSkeleton.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:trucklinkai_orignal/Core/Widgets/hciComponents.dart';
import 'package:trucklinkai_orignal/Features/Broker Module/Pages/orderDetailPage.dart';
import 'package:trucklinkai_orignal/Features/Broker%20Module/bloc/brokerBloc/brokerCubit.dart';
import 'package:trucklinkai_orignal/Features/Broker%20Module/bloc/getBrokerOrderDetail/getBrokerOrderDetailCubit.dart';
import 'package:trucklinkai_orignal/Features/Broker%20Module/bloc/getBrokerOrderDetail/getBrokerOrderDetailStates.dart';
import 'package:trucklinkai_orignal/Features/Broker%20Module/utils/brokerDateFormatter.dart';
import 'package:trucklinkai_orignal/Features/Broker%20Module/utils/brokerOrderStatus.dart';
import 'package:trucklinkai_orignal/Features/User%20Module/Widgets/ordercontainer.dart';

class BrokerOrderPage extends StatefulWidget {
  /// True when pushed as a standalone page (e.g. Dashboard "View All"),
  /// false when shown as the Orders tab of the Broker bottom navigation.
  final bool showBackButton;
  final int initialTabIndex;

  const BrokerOrderPage({
    super.key,
    this.showBackButton = false,
    this.initialTabIndex = 0,
  });

  @override
  State<BrokerOrderPage> createState() => _BrokerOrderPageState();
}

class _BrokerOrderPageState extends State<BrokerOrderPage>
    with SingleTickerProviderStateMixin {
  late TabController _tabController;
  late GetBrokerOrderDetailCubit _getBrokerOrderDetailCubit;
  final TextEditingController _searchController = TextEditingController();
  bool _isSearching = false;
  String _searchQuery = '';

  final List<String> _tabLabels = [
    "All",
    "Pending",
    "Accepted",
    "Completed",
    "Rejected",
  ];

  @override
  void initState() {
    super.initState();
    _tabController = TabController(
      length: _tabLabels.length,
      vsync: this,
      initialIndex: widget.initialTabIndex.clamp(0, _tabLabels.length - 1),
    );
    _getBrokerOrderDetailCubit = GetBrokerOrderDetailCubit();
    _subscribeToOrders();
  }

  /// One real-time listener for all of the Broker's orders. Tabs and search
  /// filter this list locally, so switching tabs is instant and never
  /// re-queries Firestore.
  void _subscribeToOrders() {
    _getBrokerOrderDetailCubit.fetchAllBrokerOrderDetails(
      context.read<BrokerCubit>().brokerId,
      null,
      limit: null,
    );
  }

  @override
  void dispose() {
    _tabController.dispose();
    _searchController.dispose();
    _getBrokerOrderDetailCubit.close();
    super.dispose();
  }

  bool _matchesTab(int tabIndex, String status) {
    switch (tabIndex) {
      case 1:
        return BrokerOrderStatus.pending.contains(status) ||
            BrokerOrderStatus.awaitingShipper.contains(status);
      case 2:
        return BrokerOrderStatus.active.contains(status);
      case 3:
        return BrokerOrderStatus.completed.contains(status);
      case 4:
        return BrokerOrderStatus.rejected.contains(status);
      default:
        return true;
    }
  }

  /// Normalises "#1024", "Order #1024" or "order no 1024" to "1024".
  String _normalizeOrderQuery(String raw) {
    return raw
        .toLowerCase()
        .replaceAll('order', '')
        .replaceAll('no', '')
        .replaceAll(RegExp(r'[#\s.:]'), '')
        .trim();
  }

  bool _matchesSearch(Map<String, dynamic> order) {
    final query = _normalizeOrderQuery(_searchQuery);
    if (query.isEmpty) return true;
    final orderNo =
        (order["orderNo"] ?? order["order_no"] ?? "").toString().toLowerCase().trim();
    return orderNo.isNotEmpty && orderNo.contains(query);
  }

  List<Map<String, dynamic>> _sortedNewestFirst(List<Map<String, dynamic>> orders) {
    final sorted = List<Map<String, dynamic>>.from(orders);
    sorted.sort((a, b) {
      final DateTime? da = BrokerDateFormatter.requestCreatedAt(a);
      final DateTime? db = BrokerDateFormatter.requestCreatedAt(b);
      if (da == null && db == null) return 0;
      if (da == null) return 1;
      if (db == null) return -1;
      return db.compareTo(da);
    });
    return sorted;
  }

  void _toggleSearch() {
    setState(() {
      _isSearching = !_isSearching;
      if (!_isSearching) {
        _searchController.clear();
        _searchQuery = '';
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final p = HciModulePalette.of(context);
    return BlocProvider.value(
      value: _getBrokerOrderDetailCubit,
      child: Scaffold(
        appBar: _buildAppBar(context, p),
        body: HciModuleCanvas(
          child: BlocBuilder<GetBrokerOrderDetailCubit, GetBrokerOrderDetailState>(
            builder: (context, state) {
              final List<Map<String, dynamic>> allOrders =
                  state is GetBrokerOrderDetailLoadedState
                      ? _sortedNewestFirst(state.orderDetails)
                      : const [];

              return Column(
                children: [
                  const SizedBox(height: 12),
                  _buildTabBar(state is GetBrokerOrderDetailLoadedState ? allOrders : null, p),
                  const SizedBox(height: 10),
                  Expanded(
                    child: TabBarView(
                      controller: _tabController,
                      children: List.generate(_tabLabels.length, (index) {
                        return _buildOrderListForTab(state, allOrders, index);
                      }),
                    ),
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }

  PreferredSizeWidget _buildAppBar(BuildContext context, HciModulePalette p) {
    return PreferredSize(
      preferredSize: const Size.fromHeight(kToolbarHeight),
      child: Container(
        decoration: BoxDecoration(gradient: p.headerGradient),
        child: AppBar(
          backgroundColor: Colors.transparent,
          foregroundColor: Colors.white,
          automaticallyImplyLeading: false,
          leading: widget.showBackButton
              ? IconButton(
                  icon: const Icon(Icons.arrow_back_ios_new_rounded, color: Colors.white, size: 19),
                  tooltip: 'Back',
                  onPressed: () => Navigator.of(context).maybePop(),
                )
              : null,
          elevation: 0,
          shadowColor: Colors.transparent,
          surfaceTintColor: Colors.transparent,
          title: _isSearching
              ? TextField(
                  controller: _searchController,
                  autofocus: true,
                  textInputAction: TextInputAction.search,
                  cursorColor: Colors.white,
                  style: AppTextStyles.body(size: 15, color: Colors.white),
                  decoration: InputDecoration(
                    filled: false,
                    hintText: "Search by Order Number",
                    hintStyle: AppTextStyles.body(
                      size: 14,
                      color: Colors.white.withValues(alpha: 0.72),
                    ),
                    border: InputBorder.none,
                    enabledBorder: InputBorder.none,
                    focusedBorder: InputBorder.none,
                    prefixText: "# ",
                    prefixStyle: AppTextStyles.display(
                      size: 15,
                      color: Colors.white,
                      weight: FontWeight.w700,
                    ),
                  ),
                  onChanged: (value) => setState(() => _searchQuery = value),
                )
              : Text(
                  "Orders",
                  style: AppTextStyles.display(
                    size: 17,
                    color: Colors.white,
                    weight: FontWeight.w700,
                  ),
                ),
          centerTitle: false,
          actions: [
            Padding(
              padding: const EdgeInsets.only(right: 12),
              child: HciHeaderPill(
                onTap: _toggleSearch,
                child: Icon(
                  _isSearching ? Icons.close_rounded : Icons.search_rounded,
                  color: Colors.white,
                  size: 18,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// [orders] is null while loading, which hides the per-tab counts.
  Widget _buildTabBar(List<Map<String, dynamic>>? orders, HciModulePalette p) {
    List<int>? counts;
    if (orders != null) {
      final searched = orders.where(_matchesSearch).toList();
      counts = List.generate(_tabLabels.length, (i) {
        return searched
            .where((o) => _matchesTab(i, BrokerOrderStatus.normalize(o["status"])))
            .length;
      });
    }

    return LayoutBuilder(
      builder: (context, constraints) {
        // Five tabs (with counts) cannot fit legibly on narrow phones, so the
        // bar scrolls there instead of truncating labels.
        final bool scrollable = constraints.maxWidth < 600;
        return Container(
          margin: const EdgeInsets.symmetric(horizontal: 14),
          padding: const EdgeInsets.all(4),
          decoration: BoxDecoration(
            color: p.surface,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: p.border),
          ),
          child: TabBar(
            controller: _tabController,
            isScrollable: scrollable,
            tabAlignment: scrollable ? TabAlignment.start : TabAlignment.fill,
            labelPadding: const EdgeInsets.symmetric(horizontal: 14),
            indicator: BoxDecoration(
              color: p.accent,
              borderRadius: BorderRadius.circular(10),
            ),
            indicatorSize: TabBarIndicatorSize.tab,
            labelColor: Colors.white,
            unselectedLabelColor: p.textSecondary,
            labelStyle: AppTextStyles.display(size: 12, weight: FontWeight.w700),
            unselectedLabelStyle: AppTextStyles.body(size: 12, weight: FontWeight.w500),
            dividerColor: Colors.transparent,
            splashBorderRadius: BorderRadius.circular(10),
            tabs: List.generate(_tabLabels.length, (i) {
              final label = counts == null ? _tabLabels[i] : "${_tabLabels[i]} (${counts[i]})";
              return Tab(height: 36, text: label);
            }),
          ),
        );
      },
    );
  }

  Widget _buildOrderListForTab(
    GetBrokerOrderDetailState state,
    List<Map<String, dynamic>> allOrders,
    int tabIndex,
  ) {
    if (state is GetBrokerOrderDetailErrorState) {
      return _buildErrorState(state.error);
    }
    if (state is! GetBrokerOrderDetailLoadedState) {
      return _buildLoadingState();
    }

    final orders = allOrders
        .where((o) =>
            _matchesTab(tabIndex, BrokerOrderStatus.normalize(o["status"])) &&
            _matchesSearch(o))
        .toList();

    if (orders.isEmpty) {
      return _buildEmptyState(tabIndex);
    }

    final p = HciModulePalette.of(context);
    return RefreshIndicator(
      color: p.accent,
      onRefresh: () async => _subscribeToOrders(),
      child: ListView.builder(
        key: PageStorageKey<String>('broker_orders_tab_$tabIndex'),
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
        itemCount: orders.length,
        itemBuilder: (context, index) => OrderCard(order: orders[index]),
      ),
    );
  }

  Widget _buildLoadingState() {
    return const OrderListSkeleton(count: 5);
  }

  Widget _buildErrorState(String error) {
    final p = HciModulePalette.of(context);
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.error_outline_rounded,
              size: 48,
              color: HciBrand.coral.withValues(alpha: 0.7),
            ),
            const SizedBox(height: 12),
            Text(
              "Couldn't load your orders",
              style: AppTextStyles.display(
                weight: FontWeight.w700,
                size: 15,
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
            ElevatedButton.icon(
              onPressed: _subscribeToOrders,
              icon: const Icon(Icons.refresh, size: 18),
              label: const Text("Retry"),
              style: ElevatedButton.styleFrom(
                backgroundColor: p.accent,
                foregroundColor: Colors.white,
                elevation: 0,
                padding: const EdgeInsets.symmetric(
                  horizontal: 20,
                  vertical: 10,
                ),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildEmptyState(int tabIndex) {
    final p = HciModulePalette.of(context);
    final currentLabel = _tabLabels[tabIndex];
    final bool searching = _normalizeOrderQuery(_searchQuery).isNotEmpty;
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
                    padding: const EdgeInsets.all(18),
                    decoration: BoxDecoration(
                      color: p.accentSoft,
                      shape: BoxShape.circle,
                    ),
                    child: Icon(
                      searching ? Icons.search_off_rounded : Icons.inventory_2_outlined,
                      size: 38,
                      color: p.accent,
                    ),
                  ),
                  const SizedBox(height: 16),
                  Text(
                    searching
                        ? "No order matches #${_searchQuery.trim()}"
                        : (currentLabel == "All"
                            ? "No orders yet"
                            : "No $currentLabel orders"),
                    textAlign: TextAlign.center,
                    style: AppTextStyles.display(
                      weight: FontWeight.w700,
                      size: 15,
                      color: p.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    searching
                        ? "Check the Order Number or try another tab"
                        : "Your orders will show up here",
                    style: AppTextStyles.body(size: 12, color: p.textSecondary),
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
      onTap: () {
        Navigator.push(
          context,
          MaterialPageRoute(
            builder: (_) => OrderDetailsPage(orderReqData: order),
          ),
        );
      },
      orderNumber: (order["orderNo"] ?? "").toString(),
      pickupLocation: (order["pickupCity"] ?? "").toString(),
      dropLocation: (order["dropCity"] ?? "").toString(),
      date: BrokerDateFormatter.formatRequestDate(order, fallback: "not specified"),
      // Shipper cancellations stay in history with an explicit label.
      status: (order["status"] ?? "").toString().toLowerCase() == "cancelled" &&
              (order["cancelled_by"] ?? "").toString() == "shipper"
          ? "Cancelled by Shipper"
          : (order["status"] ?? "").toString(),
    );
  }
}
