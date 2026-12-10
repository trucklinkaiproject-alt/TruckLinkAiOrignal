import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:trucklinkai_orignal/Core/Constants/appColors.dart';
import 'package:trucklinkai_orignal/Core/Widgets/appSkeleton.dart';
import 'package:trucklinkai_orignal/Features/Driver%20Module/utils/driverAnalyticsCalculator.dart';

/// Driver performance analytics built only from the signed-in driver's real
/// completed rides. Sources (both scoped to the driver's UID):
///  * `Driver/{uid}/ReceivedOffers` with a completed status (owner-readable).
///  * `Orders` where `assigned_driver_id == uid` (best-effort, as in
///    DriverOffersCubit) — catches rides a broker marked completed.
/// Records are de-duplicated by order ID before aggregation.
class DriverAnalyticsPage extends StatefulWidget {
  const DriverAnalyticsPage({super.key});

  @override
  State<DriverAnalyticsPage> createState() => _DriverAnalyticsPageState();
}

class _DriverAnalyticsPageState extends State<DriverAnalyticsPage> {
  StreamSubscription<QuerySnapshot<Map<String, dynamic>>>? _offersSub;
  StreamSubscription<QuerySnapshot<Map<String, dynamic>>>? _ordersSub;

  List<Map<String, dynamic>> _offers = const [];
  List<Map<String, dynamic>> _orders = const [];
  bool _offersLoaded = false;
  bool _ordersSettled = false;
  String? _error;

  String get _uid => FirebaseAuth.instance.currentUser?.uid ?? '';

  @override
  void initState() {
    super.initState();
    _listen();
  }

  @override
  void dispose() {
    _offersSub?.cancel();
    _ordersSub?.cancel();
    super.dispose();
  }

  void _listen() {
    _offersSub?.cancel();
    _ordersSub?.cancel();
    final uid = _uid;
    setState(() {
      _error = null;
      _offersLoaded = false;
      _ordersSettled = false;
    });
    if (uid.isEmpty) {
      setState(() => _error = 'You are not signed in.');
      return;
    }

    final db = FirebaseFirestore.instance;
    _offersSub = db
        .collection('Driver')
        .doc(uid)
        .collection('ReceivedOffers')
        .where('status', whereIn: DriverAnalyticsCalculator.completedStatuses.toList())
        .snapshots()
        .listen(
      (snap) {
        if (!mounted) return;
        setState(() {
          _offers = snap.docs.map((d) => {'id': d.id, ...d.data()}).toList();
          _offersLoaded = true;
          _error = null;
        });
      },
      onError: (Object e) {
        if (!mounted) return;
        setState(() {
          _error = e.toString();
          _offersLoaded = true;
        });
      },
    );

    _ordersSub = db
        .collection('Orders')
        .where('assigned_driver_id', isEqualTo: uid)
        .snapshots()
        .listen(
      (snap) {
        if (!mounted) return;
        setState(() {
          _orders = snap.docs.map((d) => {'id': d.id, 'order_id': d.id, ...d.data()}).toList();
          _ordersSettled = true;
        });
      },
      // Supplementary source: if rules reject this list query, analytics
      // still works from the driver's own ReceivedOffers records.
      onError: (Object _) {
        if (!mounted) return;
        setState(() => _ordersSettled = true);
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      backgroundColor: theme.scaffoldBackgroundColor,
      appBar: AppBar(
        backgroundColor: theme.appBarTheme.backgroundColor ?? theme.cardColor,
        automaticallyImplyLeading: false,
        elevation: 0.5,
        shadowColor: Colors.black.withValues(alpha: 0.05),
        surfaceTintColor: theme.appBarTheme.surfaceTintColor ?? theme.cardColor,
        centerTitle: true,
        title: Text(
          'Analytics',
          style: TextStyle(
            color: theme.colorScheme.onSurface,
            fontWeight: FontWeight.w800,
            fontSize: 19,
          ),
        ),
        actions: [
          IconButton(
            tooltip: 'Refresh',
            icon: Icon(Icons.refresh_rounded, color: theme.colorScheme.onSurface),
            onPressed: _listen,
          ),
          const SizedBox(width: 4),
        ],
      ),
      body: LayoutBuilder(
        builder: (context, constraints) {
          final width = constraints.maxWidth;
          final bool isMobile = width < 600;
          final double hPad = isMobile ? 16 : width * 0.10;

          if (_error != null) return _buildError(_error!);
          if (!_offersLoaded || !_ordersSettled) {
            return SingleChildScrollView(
              padding: EdgeInsets.symmetric(horizontal: hPad, vertical: 16),
              child: Column(
                children: List.generate(
                  4,
                  (_) => const Padding(
                    padding: EdgeInsets.only(bottom: 14),
                    child: ShimmerBox(height: 96, borderRadius: BorderRadius.all(Radius.circular(16))),
                  ),
                ),
              ),
            );
          }

          final rides = DriverAnalyticsCalculator.mergeCompletedRides(
            receivedOffers: _offers,
            assignedOrders: _orders,
          );
          final summary = DriverAnalyticsCalculator.summarize(rides, DateTime.now());

          return RefreshIndicator(
            color: Appcolors.tertiaryGreen,
            onRefresh: () async => _listen(),
            child: summary.isEmpty
                ? _buildEmpty()
                : ListView(
                    physics: const AlwaysScrollableScrollPhysics(),
                    padding: EdgeInsets.fromLTRB(hPad, 16, hPad, 28),
                    children: _buildContent(summary, isMobile),
                  ),
          );
        },
      ),
    );
  }

  static final NumberFormat _money = NumberFormat('#,##0');

  String _earningsLabel(DriverPeriodStats s) {
    if (s.rides > 0 && s.ridesWithoutPayout == s.rides) return 'Not recorded';
    return 'PKR ${_money.format(s.earnings)}';
  }

  String? _payoutNote(DriverPeriodStats s) {
    if (s.ridesWithoutPayout == 0 || s.ridesWithoutPayout == s.rides) return null;
    return '${s.ridesWithoutPayout} ride${s.ridesWithoutPayout == 1 ? '' : 's'} without payout';
  }

  String _formatDuration(Duration d) {
    if (d.inHours >= 1) return '${d.inHours}h ${d.inMinutes.remainder(60)}m';
    if (d.inMinutes >= 1) return '${d.inMinutes} min';
    return '${d.inSeconds}s';
  }

  List<Widget> _buildContent(DriverAnalyticsSummary s, bool isMobile) {
    final now = DateTime.now();
    final overallCards = <_StatData>[
      _StatData('Completed Rides', '${s.overall.rides}', Icons.check_circle_outline_rounded),
      _StatData('Lifetime Earnings', _earningsLabel(s.overall), Icons.account_balance_wallet_outlined,
          note: _payoutNote(s.overall)),
      if (s.averagePayout != null)
        _StatData('Avg. Payout / Ride', 'PKR ${_money.format(s.averagePayout)}', Icons.trending_up_rounded),
      if (s.averageDeliveryTime != null)
        _StatData('Avg. Delivery Time', _formatDuration(s.averageDeliveryTime!), Icons.timer_outlined),
    ];

    return [
      _SectionTitle('Today', DateFormat('EEE, dd MMM yyyy').format(now)),
      _StatGrid(isMobile: isMobile, items: [
        _StatData('Rides Completed', '${s.today.rides}', Icons.local_shipping_outlined),
        _StatData('Earnings', _earningsLabel(s.today), Icons.payments_outlined, note: _payoutNote(s.today)),
      ]),
      const SizedBox(height: 22),
      _SectionTitle('This Month', DateFormat('MMMM yyyy').format(now)),
      _StatGrid(isMobile: isMobile, items: [
        _StatData('Rides Completed', '${s.month.rides}', Icons.calendar_month_outlined),
        _StatData('Earnings', _earningsLabel(s.month), Icons.payments_outlined, note: _payoutNote(s.month)),
      ]),
      const SizedBox(height: 22),
      const _SectionTitle('Overall', 'All completed rides'),
      _StatGrid(isMobile: isMobile, items: overallCards),
      const SizedBox(height: 22),
      const _SectionTitle('Last 7 Days', 'Earnings per day'),
      _WeeklyChart(points: s.last7Days),
      if (s.ridesWithoutDate > 0) ...[
        const SizedBox(height: 14),
        _InfoNote(
          '${s.ridesWithoutDate} completed ride${s.ridesWithoutDate == 1 ? ' has' : 's have'} no completion '
          'date, so ${s.ridesWithoutDate == 1 ? 'it is' : 'they are'} counted in Overall only.',
        ),
      ],
      const SizedBox(height: 14),
      const _InfoNote('Earnings are the driver payout set by your broker for each completed ride, '
          'not the customer fare.'),
    ];
  }

  Widget _buildEmpty() {
    return LayoutBuilder(
      builder: (context, constraints) => SingleChildScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        child: ConstrainedBox(
          constraints: BoxConstraints(minHeight: constraints.maxHeight),
          child: Center(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 32),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    padding: const EdgeInsets.all(20),
                    decoration: BoxDecoration(
                      color: Appcolors.tertiaryGreen.withValues(alpha: 0.08),
                      shape: BoxShape.circle,
                    ),
                    child: const Icon(Icons.insights_rounded, size: 40, color: Appcolors.tertiaryGreen),
                  ),
                  const SizedBox(height: 16),
                  Text(
                    'No completed rides yet',
                    style: TextStyle(
                      fontWeight: FontWeight.w700,
                      fontSize: 15,
                      color: Theme.of(context).colorScheme.onSurface,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Your rides and earnings will appear here once you complete a delivery.',
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 12, color: Colors.grey.shade500),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildError(String error) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.error_outline_rounded, size: 48, color: Colors.red.shade300),
            const SizedBox(height: 12),
            Text(
              "Couldn't load analytics",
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
              maxLines: 4,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 12, color: Colors.grey.shade600),
            ),
            const SizedBox(height: 16),
            ElevatedButton.icon(
              onPressed: _listen,
              icon: const Icon(Icons.refresh, size: 18),
              label: const Text('Retry'),
              style: ElevatedButton.styleFrom(
                backgroundColor: Appcolors.tertiaryGreen,
                foregroundColor: Colors.white,
                elevation: 0,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _StatData {
  final String label;
  final String value;
  final IconData icon;
  final String? note;
  const _StatData(this.label, this.value, this.icon, {this.note});
}

class _SectionTitle extends StatelessWidget {
  final String title;
  final String subtitle;
  const _SectionTitle(this.title, this.subtitle);

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Text(
            title,
            style: TextStyle(
              fontSize: 16.5,
              fontWeight: FontWeight.w800,
              color: Theme.of(context).colorScheme.onSurface,
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              subtitle,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 12, color: Colors.grey.shade500),
            ),
          ),
        ],
      ),
    );
  }
}

class _StatGrid extends StatelessWidget {
  final bool isMobile;
  final List<_StatData> items;
  const _StatGrid({required this.isMobile, required this.items});

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final int columns = isMobile ? 2 : 4;
        const double gap = 12;
        final double itemWidth = (constraints.maxWidth - gap * (columns - 1)) / columns;
        return Wrap(
          spacing: gap,
          runSpacing: gap,
          children: items
              .map((d) => SizedBox(width: itemWidth, child: _StatCard(data: d)))
              .toList(),
        );
      },
    );
  }
}

class _StatCard extends StatelessWidget {
  final _StatData data;
  const _StatCard({required this.data});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      constraints: const BoxConstraints(minHeight: 104),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: theme.cardColor,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: Appcolors.tertiaryGreen.withValues(alpha: 0.18)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.04),
            blurRadius: 8,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            padding: const EdgeInsets.all(7),
            decoration: BoxDecoration(
              color: Appcolors.tertiaryGreen.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Icon(data.icon, size: 18, color: Appcolors.tertiaryGreen),
          ),
          const SizedBox(height: 10),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              data.value,
              maxLines: 1,
              style: TextStyle(
                fontSize: 19,
                fontWeight: FontWeight.w800,
                color: theme.colorScheme.onSurface,
              ),
            ),
          ),
          const SizedBox(height: 2),
          Text(
            data.label,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 12, color: Colors.grey.shade600, fontWeight: FontWeight.w600),
          ),
          if (data.note != null) ...[
            const SizedBox(height: 4),
            Text(
              data.note!,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 10.5, color: Colors.orange.shade700),
            ),
          ],
        ],
      ),
    );
  }
}

/// Simple bar chart drawn with plain widgets (no chart dependency).
class _WeeklyChart extends StatelessWidget {
  final List<DriverDailyPoint> points;
  const _WeeklyChart({required this.points});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final double maxEarning = points.fold<double>(0, (m, p) => p.earnings > m ? p.earnings : m);
    final int totalRides = points.fold<int>(0, (s, p) => s + p.rides);
    final compact = NumberFormat.compact();
    const double barArea = 120;

    return Container(
      padding: const EdgeInsets.fromLTRB(12, 16, 12, 12),
      decoration: BoxDecoration(
        color: theme.cardColor,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: Appcolors.tertiaryGreen.withValues(alpha: 0.18)),
      ),
      child: totalRides == 0
          ? SizedBox(
              height: 80,
              child: Center(
                child: Text(
                  'No completed rides in the last 7 days',
                  style: TextStyle(fontSize: 12.5, color: Colors.grey.shade500),
                ),
              ),
            )
          : Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: points.map((p) {
                final double ratio = maxEarning > 0 ? p.earnings / maxEarning : 0;
                final bool isToday = identical(p, points.last);
                return Expanded(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        SizedBox(
                          height: 14,
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Text(
                              p.earnings > 0 ? compact.format(p.earnings) : (p.rides > 0 ? '${p.rides}' : ''),
                              style: TextStyle(fontSize: 10, color: Colors.grey.shade600),
                            ),
                          ),
                        ),
                        const SizedBox(height: 4),
                        Container(
                          height: p.rides == 0 ? 3 : (barArea * ratio).clamp(6.0, barArea),
                          decoration: BoxDecoration(
                            color: p.rides == 0
                                ? Colors.grey.shade300
                                : Appcolors.tertiaryGreen.withValues(alpha: isToday ? 1 : 0.7),
                            borderRadius: BorderRadius.circular(6),
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          DateFormat('EEE').format(p.day),
                          style: TextStyle(
                            fontSize: 10.5,
                            fontWeight: isToday ? FontWeight.w800 : FontWeight.w500,
                            color: isToday ? Appcolors.tertiaryGreen : Colors.grey.shade600,
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              }).toList(),
            ),
    );
  }
}

class _InfoNote extends StatelessWidget {
  final String text;
  const _InfoNote(this.text);

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(Icons.info_outline_rounded, size: 15, color: Colors.grey.shade500),
        const SizedBox(width: 6),
        Expanded(
          child: Text(text, style: TextStyle(fontSize: 11.5, color: Colors.grey.shade600)),
        ),
      ],
    );
  }
}
