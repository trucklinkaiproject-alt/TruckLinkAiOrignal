
import 'package:flutter/material.dart';
import 'package:trucklinkai_orignal/Core/Widgets/appSkeleton.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:trucklinkai_orignal/Core/Constants/appColors.dart';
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
    return BlocProvider.value(
      value: _getBrokerOrderDetailCubit,
      child: Scaffold(
        backgroundColor: Theme.of(context).scaffoldBackgroundColor,
        appBar: _buildAppBar(context),
        body: BlocBuilder<GetBrokerOrderDetailCubit, GetBrokerOrderDetailState>(
          builder: (context, state) {
            final List<Map<String, dynamic>> allOrders =
                state is GetBrokerOrderDetailLoadedState
                    ? _sortedNewestFirst(state.orderDetails)
                    : const [];

            return Column(
              children: [
                const SizedBox(height: 12),
                _buildTabBar(state is GetBrokerOrderDetailLoadedState ? allOrders : null),
                const SizedBox(height: 12),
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
    );
  }

  PreferredSizeWidget _buildAppBar(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final appBarTheme = Theme.of(context).appBarTheme;
    return AppBar(
      backgroundColor: appBarTheme.backgroundColor ?? Theme.of(context).cardColor,
      automaticallyImplyLeading: false,
      leading: widget.showBackButton
          ? IconButton(
              icon: Icon(Icons.arrow_back_ios_new_rounded, color: colorScheme.onSurface, size: 20),
              tooltip: 'Back',
              onPressed: () => Navigator.of(context).maybePop(),
            )
          : null,
      elevation: 0.5,
      shadowColor: Colors.black.withValues(alpha: 0.05),
      surfaceTintColor: appBarTheme.surfaceTintColor ?? Theme.of(context).cardColor,
      title: _isSearching
          ? TextField(
              controller: _searchController,
              autofocus: true,
              textInputAction: TextInputAction.search,
              cursorColor: Appcolors.secondaryPurple,
              style: TextStyle(color: colorScheme.onSurface, fontSize: 15),
              decoration: InputDecoration(
                hintText: "Search by Order Number",
                hintStyle: TextStyle(color: colorScheme.onSurfaceVariant, fontSize: 14),
                border: InputBorder.none,
                prefixText: "# ",
                prefixStyle: TextStyle(
                  color: Appcolors.secondaryPurple,
                  fontWeight: FontWeight.w700,
                ),
              ),
              onChanged: (value) => setState(() => _searchQuery = value),
            )
          : Text(
              "Order History",
              style: TextStyle(
                color: colorScheme.onSurface,
                fontWeight: FontWeight.w700,
                fontSize: 18,
              ),
            ),
      centerTitle: false,
      actions: [
        IconButton(
          icon: Icon(
            _isSearching ? Icons.close_rounded : Icons.search,
            color: colorScheme.onSurface,
          ),
          tooltip: _isSearching ? 'Close search' : 'Search by Order Number',
          onPressed: _toggleSearch,
        ),
        const SizedBox(width: 4),
      ],
    );
  }

  /// [orders] is null while loading, which hides the per-tab counts.
  Widget _buildTabBar(List<Map<String, dynamic>>? orders) {
    final theme = Theme.of(context);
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
          margin: const EdgeInsets.symmetric(horizontal: 10),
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
            tabAlignment: scrollable ? TabAlignment.start : TabAlignment.fill,
            labelPadding: const EdgeInsets.symmetric(horizontal: 14),
            indicator: BoxDecoration(
              color: Appcolors.secondaryPurple,
              borderRadius: BorderRadius.circular(30),
              boxShadow: [
                BoxShadow(
                  color: Appcolors.secondaryPurple.withValues(alpha: 0.3),
                  blurRadius: 6,
                  offset: const Offset(0, 2),
                ),
              ],
            ),
            indicatorSize: TabBarIndicatorSize.tab,
            labelColor: Colors.white,
            unselectedLabelColor: theme.colorScheme.onSurfaceVariant,
            labelStyle: const TextStyle(fontWeight: FontWeight.w700, fontSize: 12.5),
            unselectedLabelStyle: const TextStyle(fontWeight: FontWeight.w500, fontSize: 12.5),
            dividerColor: Colors.transparent,
            splashBorderRadius: BorderRadius.circular(30),
            tabs: List.generate(_tabLabels.length, (i) {
              final label = counts == null ? _tabLabels[i] : "${_tabLabels[i]} (${counts[i]})";
              return Tab(height: 38, text: label);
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

    return RefreshIndicator(
      color: Appcolors.secondaryPurple,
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
            const SizedBox(height: 12),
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
              style: TextStyle(fontSize: 12, color: Theme.of(context).colorScheme.onSurfaceVariant),
            ),
            const SizedBox(height: 16),
            ElevatedButton.icon(
              onPressed: _subscribeToOrders,
              icon: const Icon(Icons.refresh, size: 18),
              label: const Text("Retry"),
              style: ElevatedButton.styleFrom(
                backgroundColor: Appcolors.secondaryPurple,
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

  Widget _buildEmptyState(int tabIndex) {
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
                    padding: const EdgeInsets.all(20),
                    decoration: BoxDecoration(
                      color: Appcolors.secondaryPurple.withValues(alpha: 0.08),
                      shape: BoxShape.circle,
                    ),
                    child: Icon(
                      searching ? Icons.search_off_rounded : Icons.inventory_2_outlined,
                      size: 40,
                      color: Appcolors.secondaryPurple,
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
                    style: TextStyle(
                      fontWeight: FontWeight.w600,
                      fontSize: 15,
                      color: Theme.of(context).colorScheme.onSurface,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    searching
                        ? "Check the Order Number or try another tab"
                        : "Your orders will show up here",
                    style: TextStyle(fontSize: 12, color: Theme.of(context).colorScheme.onSurfaceVariant),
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
