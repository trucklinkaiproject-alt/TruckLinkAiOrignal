import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:trucklinkai_orignal/Core/Constants/appColors.dart';
import 'package:trucklinkai_orignal/Core/Widgets/appSkeleton.dart';
import 'package:trucklinkai_orignal/Features/Driver%20Module/utils/driverAnalyticsCalculator.dart';

const Color _green = Appcolors.tertiaryGreen;
const Color _greenDeep = Color(0xFF0F7A5A);
final NumberFormat _money = NumberFormat('#,##0');
final NumberFormat _compact = NumberFormat.compact();

String _pkr(double v) => 'PKR ${_money.format(v)}';

/// Driver earnings & performance dashboard, built only from the signed-in
/// driver's real orders. Sources (both scoped to the driver's UID):
///  * `Driver/{uid}/ReceivedOffers` (owner-readable, every offer status).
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

  DateTime _selected = DriverAnalyticsCalculator.dayStart(DateTime.now());

  String get _uid => FirebaseAuth.instance.currentUser?.uid ?? '';

  DateTime get _today => DriverAnalyticsCalculator.dayStart(DateTime.now());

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
    _offersSub = db.collection('Driver').doc(uid).collection('ReceivedOffers').snapshots().listen(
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

  void _select(DateTime day) {
    final d = DriverAnalyticsCalculator.dayStart(day);
    if (d.isAfter(_today)) return; // no future dates
    setState(() => _selected = d);
  }

  Future<void> _pickDate() async {
    final today = _today;
    final picked = await showDatePicker(
      context: context,
      initialDate: _selected.isAfter(today) ? today : _selected,
      firstDate: DateTime(2020, 1, 1),
      lastDate: today,
      helpText: 'Select analytics date',
      builder: (context, child) => Theme(
        data: Theme.of(context).copyWith(
          colorScheme: Theme.of(context).colorScheme.copyWith(
                primary: _green,
                onPrimary: Colors.white,
              ),
        ),
        child: child!,
      ),
    );
    if (picked != null) _select(picked);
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
      body: _error != null
          ? _buildError(_error!)
          : (!_offersLoaded || !_ordersSettled)
              ? _AnalyticsFrame(onRefresh: () async => _listen(), builder: _skeleton)
              : DriverAnalyticsDashboard(
                  records: DriverAnalyticsCalculator.mergeOrders(
                    receivedOffers: _offers,
                    assignedOrders: _orders,
                  ),
                  selected: _selected,
                  today: _today,
                  onSelect: _select,
                  onPickDate: _pickDate,
                  onRefresh: () async => _listen(),
                ),
    );
  }

  List<Widget> _skeleton(bool wide) {
    const r = BorderRadius.all(Radius.circular(20));
    Widget pair(double h) => wide
        ? Row(children: [
            Expanded(child: ShimmerBox(height: h, borderRadius: r)),
            const SizedBox(width: 16),
            Expanded(child: ShimmerBox(height: h, borderRadius: r)),
          ])
        : Column(children: [
            ShimmerBox(height: h, borderRadius: r),
            const SizedBox(height: 16),
            ShimmerBox(height: h, borderRadius: r),
          ]);
    return [
      const ShimmerBox(height: 132, borderRadius: r),
      const SizedBox(height: 16),
      const ShimmerBox(height: 72, borderRadius: r),
      const SizedBox(height: 16),
      pair(220),
      const SizedBox(height: 16),
      const ShimmerBox(height: 220, borderRadius: r),
    ];
  }

  Widget _buildError(String error) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              padding: const EdgeInsets.all(18),
              decoration: BoxDecoration(color: Colors.red.withValues(alpha: 0.08), shape: BoxShape.circle),
              child: Icon(Icons.cloud_off_rounded, size: 40, color: Colors.red.shade300),
            ),
            const SizedBox(height: 14),
            Text(
              "Couldn't load analytics",
              style: TextStyle(
                fontWeight: FontWeight.w700,
                fontSize: 16,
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
                backgroundColor: _green,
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

/// Centered, width-capped scrolling frame shared by the dashboard and its
/// loading skeleton. [builder] receives whether the layout is wide.
class _AnalyticsFrame extends StatelessWidget {
  final Future<void> Function() onRefresh;
  final List<Widget> Function(bool wide) builder;
  const _AnalyticsFrame({required this.onRefresh, required this.builder});

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final double hPad = constraints.maxWidth < 600 ? 16 : 24;
        final double contentWidth = (constraints.maxWidth - hPad * 2).clamp(0, 1180).toDouble();
        final bool wide = contentWidth >= 860;
        return RefreshIndicator(
          color: _green,
          onRefresh: onRefresh,
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: EdgeInsets.symmetric(horizontal: hPad, vertical: 16),
            children: [
              Center(
                child: SizedBox(
                  width: contentWidth,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: builder(wide),
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

/// The analytics dashboard for already-merged driver order records.
/// Firebase-free so it can be rendered in widget tests.
class DriverAnalyticsDashboard extends StatelessWidget {
  final List<DriverOrderRecord> records;
  final DateTime selected;
  final DateTime today;
  final ValueChanged<DateTime> onSelect;
  final VoidCallback onPickDate;
  final Future<void> Function() onRefresh;

  const DriverAnalyticsDashboard({
    super.key,
    required this.records,
    required this.selected,
    required this.today,
    required this.onSelect,
    required this.onPickDate,
    required this.onRefresh,
  });

  @override
  Widget build(BuildContext context) {
    final a = DriverAnalyticsCalculator.forDate(records, selected);
    return _AnalyticsFrame(onRefresh: onRefresh, builder: (wide) => _content(a, wide));
  }

  List<Widget> _content(DriverDateAnalytics a, bool wide) {
    final daySection = _DayPanel(analytics: a, isToday: a.selectedDay == today);
    final monthSection = _MonthPanel(analytics: a);
    final dailyChart = _ChartCard(
      title: 'Daily Earnings',
      subtitle: '${DateFormat('MMMM yyyy').format(a.selectedDay)} · tap a day to view it',
      icon: Icons.bar_chart_rounded,
      child: _DailyBarChart(
        points: a.monthDaily,
        selected: a.selectedDay,
        today: today,
        onSelect: onSelect,
      ),
    );
    final sixMonthChart = _ChartCard(
      title: 'Monthly Trend',
      subtitle: 'Last 6 months to ${DateFormat('MMM yyyy').format(a.selectedDay)}',
      icon: Icons.show_chart_rounded,
      child: _MonthlyTrendChart(points: a.sixMonths, selectedMonth: a.selectedDay),
    );

    Widget sideBySide(Widget left, Widget right, {int leftFlex = 1, int rightFlex = 1}) => wide
        ? IntrinsicHeight(
            child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Expanded(flex: leftFlex, child: left),
              const SizedBox(width: 16),
              Expanded(flex: rightFlex, child: right),
            ]),
          )
        : Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            left,
            const SizedBox(height: 16),
            right,
          ]);

    return [
      _HeroHeader(overall: a.overall),
      const SizedBox(height: 16),
      _DateSelector(
        selected: a.selectedDay,
        today: today,
        onPrevious: () => onSelect(a.selectedDay.subtract(const Duration(days: 1))),
        onNext: () => onSelect(DateTime(a.selectedDay.year, a.selectedDay.month, a.selectedDay.day + 1)),
        onToday: () => onSelect(today),
        onPick: onPickDate,
      ),
      const SizedBox(height: 16),
      sideBySide(daySection, monthSection),
      const SizedBox(height: 16),
      sideBySide(dailyChart, sixMonthChart, leftFlex: 3, rightFlex: 2),
      const SizedBox(height: 16),
      _InsightsCard(analytics: a),
      const SizedBox(height: 12),
      _Note(
        a.ridesWithoutDate > 0
            ? 'Earnings are the driver payout set by your broker for each completed ride — never the '
                'customer fare. ${a.ridesWithoutDate} completed ride${a.ridesWithoutDate == 1 ? ' has' : 's have'} '
                'no completion date and ${a.ridesWithoutDate == 1 ? 'is' : 'are'} counted in lifetime totals only.'
            : 'Earnings are the driver payout set by your broker for each completed ride — never the customer fare.',
      ),
      const SizedBox(height: 12),
    ];
  }

}

// ══════════════════════════════════════════════════════════════════════════════
// BUILDING BLOCKS
// ══════════════════════════════════════════════════════════════════════════════

BoxDecoration _cardDecoration(BuildContext context) {
  final theme = Theme.of(context);
  final dark = theme.brightness == Brightness.dark;
  return BoxDecoration(
    color: theme.cardColor,
    borderRadius: BorderRadius.circular(20),
    border: Border.all(color: dark ? Colors.white10 : const Color(0xFFE7EEEA)),
    boxShadow: [
      BoxShadow(
        color: Colors.black.withValues(alpha: dark ? 0.25 : 0.05),
        blurRadius: 14,
        offset: const Offset(0, 4),
      ),
    ],
  );
}

String _earnings(DriverPeriodStats s) {
  if (s.rides > 0 && !s.hasEarnings) return 'Not recorded';
  return _pkr(s.earnings);
}

String? _missingPayoutNote(DriverPeriodStats s) {
  if (s.ridesWithoutPayout == 0 || !s.hasEarnings) return null;
  return '${s.ridesWithoutPayout} ride${s.ridesWithoutPayout == 1 ? '' : 's'} without a recorded payout';
}

class _HeroHeader extends StatelessWidget {
  final DriverPeriodStats overall;
  const _HeroHeader({required this.overall});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(20, 20, 20, 18),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(22),
        gradient: const LinearGradient(
          colors: [_green, _greenDeep],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        boxShadow: [
          BoxShadow(color: _green.withValues(alpha: 0.30), blurRadius: 18, offset: const Offset(0, 8)),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(9),
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.18),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: const Icon(Icons.insights_rounded, color: Colors.white, size: 22),
              ),
              const SizedBox(width: 12),
              const Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Earnings & Performance',
                      style: TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.w800),
                    ),
                    SizedBox(height: 2),
                    Text(
                      'Your completed rides and driver payouts, by day and month',
                      style: TextStyle(color: Colors.white70, fontSize: 12.5),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 18),
          Wrap(
            spacing: 28,
            runSpacing: 12,
            children: [
              _HeroFigure(label: 'Lifetime earnings', value: _earnings(overall)),
              _HeroFigure(label: 'Completed rides', value: '${overall.rides}'),
              if (overall.averagePayout != null)
                _HeroFigure(label: 'Avg. per ride', value: _pkr(overall.averagePayout!)),
            ],
          ),
        ],
      ),
    );
  }
}

class _HeroFigure extends StatelessWidget {
  final String label;
  final String value;
  const _HeroFigure({required this.label, required this.value});

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(value,
            style: const TextStyle(color: Colors.white, fontSize: 22, fontWeight: FontWeight.w800, height: 1.1)),
        const SizedBox(height: 2),
        Text(label, style: const TextStyle(color: Colors.white70, fontSize: 11.5, fontWeight: FontWeight.w600)),
      ],
    );
  }
}

class _DateSelector extends StatelessWidget {
  final DateTime selected;
  final DateTime today;
  final VoidCallback onPrevious;
  final VoidCallback onNext;
  final VoidCallback onToday;
  final VoidCallback onPick;

  const _DateSelector({
    required this.selected,
    required this.today,
    required this.onPrevious,
    required this.onNext,
    required this.onToday,
    required this.onPick,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final bool isToday = selected == today;
    final bool canGoNext = selected.isBefore(today);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
      decoration: _cardDecoration(context),
      child: Row(
        children: [
          IconButton(
            tooltip: 'Previous day',
            onPressed: onPrevious,
            icon: const Icon(Icons.chevron_left_rounded),
          ),
          Expanded(
            child: InkWell(
              borderRadius: BorderRadius.circular(14),
              onTap: onPick,
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 6),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Container(
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        color: _green.withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: const Icon(Icons.calendar_month_rounded, color: _green, size: 20),
                    ),
                    const SizedBox(width: 10),
                    Flexible(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            isToday ? 'Selected date · Today' : 'Selected date · ${DateFormat('EEEE').format(selected)}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(fontSize: 11.5, color: Colors.grey.shade600, fontWeight: FontWeight.w600),
                          ),
                          const SizedBox(height: 2),
                          FittedBox(
                            fit: BoxFit.scaleDown,
                            alignment: Alignment.centerLeft,
                            child: Text(
                              DateFormat('d MMMM yyyy').format(selected),
                              style: TextStyle(
                                fontSize: 16.5,
                                fontWeight: FontWeight.w800,
                                color: theme.colorScheme.onSurface,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          if (!isToday)
            Padding(
              padding: const EdgeInsets.only(right: 2),
              child: TextButton(
                onPressed: onToday,
                style: TextButton.styleFrom(
                  foregroundColor: _green,
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  minimumSize: const Size(0, 36),
                ),
                child: const Text('Today', style: TextStyle(fontWeight: FontWeight.w700)),
              ),
            ),
          IconButton(
            tooltip: canGoNext ? 'Next day' : 'Future dates are not available',
            onPressed: canGoNext ? onNext : null,
            icon: const Icon(Icons.chevron_right_rounded),
          ),
        ],
      ),
    );
  }
}

class _SectionHeader extends StatelessWidget {
  final String title;
  final String subtitle;
  final IconData icon;
  const _SectionHeader({required this.title, required this.subtitle, required this.icon});

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Icon(icon, size: 19, color: _green),
        const SizedBox(width: 8),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: TextStyle(
                  fontSize: 15.5,
                  fontWeight: FontWeight.w800,
                  color: Theme.of(context).colorScheme.onSurface,
                ),
              ),
              Text(
                subtitle,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 11.5, color: Colors.grey.shade500),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// Big primary figure plus a row of secondary metric tiles.
class _PeriodSummary extends StatelessWidget {
  final DriverPeriodStats stats;
  final String earningsLabel;
  final List<_MetricData> metrics;
  const _PeriodSummary({required this.stats, required this.earningsLabel, required this.metrics});

  @override
  Widget build(BuildContext context) {
    final note = _missingPayoutNote(stats);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: _green.withValues(alpha: 0.08),
            borderRadius: BorderRadius.circular(16),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(earningsLabel,
                  style: TextStyle(fontSize: 12, color: Colors.grey.shade600, fontWeight: FontWeight.w600)),
              const SizedBox(height: 4),
              FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: Text(
                  _earnings(stats),
                  style: const TextStyle(fontSize: 28, fontWeight: FontWeight.w800, color: _greenDeep),
                ),
              ),
              if (note != null) ...[
                const SizedBox(height: 4),
                Text(note, style: TextStyle(fontSize: 11, color: Colors.orange.shade700)),
              ],
            ],
          ),
        ),
        const SizedBox(height: 12),
        // Equal-width tiles via Expanded (no LayoutBuilder, so the panel can
        // be height-matched with IntrinsicHeight on wide screens).
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (int i = 0; i < metrics.length; i++) ...[
              if (i > 0) const SizedBox(width: 10),
              Expanded(child: _MetricTile(data: metrics[i])),
            ],
          ],
        ),
      ],
    );
  }
}

class _MetricData {
  final String label;
  final String value;
  final IconData icon;
  const _MetricData(this.label, this.value, this.icon);
}

class _MetricTile extends StatelessWidget {
  final _MetricData data;
  const _MetricTile({required this.data});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: theme.brightness == Brightness.dark ? Colors.white12 : const Color(0xFFE7EEEA)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(data.icon, size: 18, color: _green),
          const SizedBox(height: 8),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              data.value,
              maxLines: 1,
              style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: theme.colorScheme.onSurface),
            ),
          ),
          const SizedBox(height: 2),
          Text(
            data.label,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 11, color: Colors.grey.shade600, fontWeight: FontWeight.w600),
          ),
        ],
      ),
    );
  }
}

class _StatusChips extends StatelessWidget {
  final String caption;
  final DriverStatusCounts counts;
  const _StatusChips({required this.caption, required this.counts});

  @override
  Widget build(BuildContext context) {
    Widget chip(String label, int n, Color color) => Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
          decoration: BoxDecoration(
            color: color.withValues(alpha: 0.10),
            borderRadius: BorderRadius.circular(20),
          ),
          child: Text('$label $n', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: color)),
        );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(caption, style: TextStyle(fontSize: 11.5, color: Colors.grey.shade600, fontWeight: FontWeight.w600)),
        const SizedBox(height: 6),
        Wrap(spacing: 8, runSpacing: 6, children: [
          chip('In progress', counts.active, const Color(0xFF2563EB)),
          chip('Pending', counts.pending, const Color(0xFFD97706)),
          chip('Cancelled', counts.cancelled, const Color(0xFFDC2626)),
        ]),
      ],
    );
  }
}

class _DayPanel extends StatelessWidget {
  final DriverDateAnalytics analytics;
  final bool isToday;
  const _DayPanel({required this.analytics, required this.isToday});

  @override
  Widget build(BuildContext context) {
    final a = analytics;
    final dateText = DateFormat('d MMM yyyy').format(a.selectedDay);
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: _cardDecoration(context),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _SectionHeader(
            title: isToday ? "Today's Performance" : 'Day Performance',
            subtitle: dateText,
            icon: Icons.today_rounded,
          ),
          const SizedBox(height: 14),
          if (a.day.rides == 0)
            _InlineEmpty(
              icon: Icons.local_shipping_outlined,
              title: 'No completed rides on $dateText',
              message: 'Rides you complete on this date will appear here.',
            )
          else
            _PeriodSummary(
              stats: a.day,
              earningsLabel: 'Earnings on this day',
              metrics: [
                _MetricData('Completed rides', '${a.day.rides}', Icons.check_circle_outline_rounded),
                _MetricData(
                  'Avg. per ride',
                  a.day.averagePayout != null ? _pkr(a.day.averagePayout!) : '—',
                  Icons.trending_up_rounded,
                ),
              ],
            ),
          const SizedBox(height: 14),
          _StatusChips(caption: 'Other orders offered to you this day', counts: a.dayOtherOrders),
        ],
      ),
    );
  }
}

class _MonthPanel extends StatelessWidget {
  final DriverDateAnalytics analytics;
  const _MonthPanel({required this.analytics});

  @override
  Widget build(BuildContext context) {
    final a = analytics;
    final monthText = DateFormat('MMMM yyyy').format(a.selectedDay);
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: _cardDecoration(context),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _SectionHeader(title: 'Monthly Performance', subtitle: monthText, icon: Icons.calendar_view_month_rounded),
          const SizedBox(height: 14),
          _PeriodSummary(
            stats: a.month,
            earningsLabel: 'Earnings in $monthText',
            metrics: [
              _MetricData('Completed rides', '${a.month.rides}', Icons.check_circle_outline_rounded),
              _MetricData(
                'Avg. per ride',
                a.month.averagePayout != null ? _pkr(a.month.averagePayout!) : '—',
                Icons.trending_up_rounded,
              ),
              _MetricData(
                'Best day',
                a.bestDayOfMonth != null ? DateFormat('d MMM').format(a.bestDayOfMonth!.start) : '—',
                Icons.emoji_events_outlined,
              ),
            ],
          ),
          const SizedBox(height: 14),
          _StatusChips(caption: 'Other orders offered to you this month', counts: a.monthOtherOrders),
        ],
      ),
    );
  }
}

class _ChartCard extends StatelessWidget {
  final String title;
  final String subtitle;
  final IconData icon;
  final Widget child;
  const _ChartCard({required this.title, required this.subtitle, required this.icon, required this.child});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: _cardDecoration(context),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _SectionHeader(title: title, subtitle: subtitle, icon: icon),
          const SizedBox(height: 16),
          child,
        ],
      ),
    );
  }
}

/// Earnings per day of the selected month, drawn with plain widgets.
/// Bars only reflect real completed rides; future days are greyed out.
class _DailyBarChart extends StatelessWidget {
  final List<DriverTrendPoint> points;
  final DateTime selected;
  final DateTime today;
  final ValueChanged<DateTime> onSelect;
  const _DailyBarChart({required this.points, required this.selected, required this.today, required this.onSelect});

  @override
  Widget build(BuildContext context) {
    final totalRides = points.fold<int>(0, (s, p) => s + p.rides);
    if (totalRides == 0) {
      return const _ChartEmpty(message: 'No completed rides this month yet');
    }
    final maxEarning = points.fold<double>(0, (m, p) => p.earnings > m ? p.earnings : m);
    final maxRides = points.fold<int>(0, (m, p) => p.rides > m ? p.rides : m);
    // If no payouts are recorded, scale bars by ride count instead.
    final bool byEarnings = maxEarning > 0;
    const double barArea = 150;

    return Column(
      children: [
        Row(
          children: [
            Text(
              byEarnings ? 'Peak ${_pkr(maxEarning)}' : 'Bars show completed rides (no payouts recorded)',
              style: TextStyle(fontSize: 11, color: Colors.grey.shade500),
            ),
          ],
        ),
        const SizedBox(height: 8),
        SizedBox(
          height: barArea + 22,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: points.map((p) {
              final bool isFuture = p.start.isAfter(today);
              final bool isSelected = p.start == selected;
              final double ratio =
                  byEarnings ? p.earnings / maxEarning : (maxRides > 0 ? p.rides / maxRides : 0);
              final double h = p.rides == 0 ? 3 : (barArea * ratio).clamp(6.0, barArea);
              final int d = p.start.day;
              final bool showLabel = d == 1 || d % 5 == 0 || isSelected;
              return Expanded(
                child: Tooltip(
                  message: isFuture
                      ? '${DateFormat('d MMM').format(p.start)} · future date'
                      : '${DateFormat('d MMM').format(p.start)} · ${p.rides} ride${p.rides == 1 ? '' : 's'}'
                          '${p.earnings > 0 ? ' · ${_pkr(p.earnings)}' : ''}',
                  child: InkWell(
                    onTap: isFuture ? null : () => onSelect(p.start),
                    borderRadius: BorderRadius.circular(4),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.end,
                      children: [
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 1.5),
                          child: Container(
                            height: h,
                            decoration: BoxDecoration(
                              color: isFuture
                                  ? Colors.grey.withValues(alpha: 0.12)
                                  : p.rides == 0
                                      ? Colors.grey.withValues(alpha: 0.28)
                                      : isSelected
                                          ? _greenDeep
                                          : _green.withValues(alpha: 0.55),
                              borderRadius: BorderRadius.circular(4),
                            ),
                          ),
                        ),
                        const SizedBox(height: 6),
                        SizedBox(
                          height: 16,
                          child: showLabel
                              ? FittedBox(
                                  fit: BoxFit.scaleDown,
                                  child: Text(
                                    '$d',
                                    style: TextStyle(
                                      fontSize: 10,
                                      fontWeight: isSelected ? FontWeight.w800 : FontWeight.w500,
                                      color: isSelected ? _greenDeep : Colors.grey.shade500,
                                    ),
                                  ),
                                )
                              : null,
                        ),
                      ],
                    ),
                  ),
                ),
              );
            }).toList(),
          ),
        ),
      ],
    );
  }
}

/// Earnings per month for the six months ending at the selected month.
class _MonthlyTrendChart extends StatelessWidget {
  final List<DriverTrendPoint> points;
  final DateTime selectedMonth;
  const _MonthlyTrendChart({required this.points, required this.selectedMonth});

  @override
  Widget build(BuildContext context) {
    final totalRides = points.fold<int>(0, (s, p) => s + p.rides);
    if (totalRides == 0) {
      return const _ChartEmpty(message: 'No completed rides in these 6 months');
    }
    final maxEarning = points.fold<double>(0, (m, p) => p.earnings > m ? p.earnings : m);
    final maxRides = points.fold<int>(0, (m, p) => p.rides > m ? p.rides : m);
    final bool byEarnings = maxEarning > 0;
    const double barArea = 150;

    return SizedBox(
      height: barArea + 60,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: points.map((p) {
          final bool isSelected = p.start.year == selectedMonth.year && p.start.month == selectedMonth.month;
          final double ratio = byEarnings ? p.earnings / maxEarning : (maxRides > 0 ? p.rides / maxRides : 0);
          final double h = p.rides == 0 ? 3 : (barArea * ratio).clamp(6.0, barArea);
          final String top = byEarnings
              ? (p.earnings > 0 ? _compact.format(p.earnings) : '')
              : (p.rides > 0 ? '${p.rides}' : '');
          return Expanded(
            child: Tooltip(
              message: '${DateFormat('MMMM yyyy').format(p.start)} · ${p.rides} ride${p.rides == 1 ? '' : 's'}'
                  '${p.earnings > 0 ? ' · ${_pkr(p.earnings)}' : ''}',
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 5),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    SizedBox(
                      height: 16,
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(top, style: TextStyle(fontSize: 10.5, color: Colors.grey.shade600)),
                      ),
                    ),
                    const SizedBox(height: 4),
                    Container(
                      height: h,
                      decoration: BoxDecoration(
                        gradient: p.rides == 0
                            ? null
                            : LinearGradient(
                                colors: isSelected
                                    ? const [_green, _greenDeep]
                                    : [_green.withValues(alpha: 0.35), _green.withValues(alpha: 0.6)],
                                begin: Alignment.topCenter,
                                end: Alignment.bottomCenter,
                              ),
                        color: p.rides == 0 ? Colors.grey.withValues(alpha: 0.28) : null,
                        borderRadius: BorderRadius.circular(8),
                      ),
                    ),
                    const SizedBox(height: 8),
                    SizedBox(
                      height: 16,
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(
                          DateFormat('MMM').format(p.start),
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: isSelected ? FontWeight.w800 : FontWeight.w500,
                            color: isSelected ? _greenDeep : Colors.grey.shade600,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          );
        }).toList(),
      ),
    );
  }
}

class _InsightsCard extends StatelessWidget {
  final DriverDateAnalytics analytics;
  const _InsightsCard({required this.analytics});

  String _duration(Duration d) {
    if (d.inHours >= 1) return '${d.inHours}h ${d.inMinutes.remainder(60)}m';
    if (d.inMinutes >= 1) return '${d.inMinutes} min';
    return '${d.inSeconds}s';
  }

  @override
  Widget build(BuildContext context) {
    final a = analytics;
    final items = <_MetricData>[
      _MetricData('Lifetime completed rides', '${a.overall.rides}', Icons.verified_outlined),
      _MetricData('Lifetime earnings', _earnings(a.overall), Icons.account_balance_wallet_outlined),
      if (a.overall.averagePayout != null)
        _MetricData('Avg. payout per ride', _pkr(a.overall.averagePayout!), Icons.trending_up_rounded),
      if (a.averageDeliveryTime != null)
        _MetricData('Avg. delivery time', _duration(a.averageDeliveryTime!), Icons.timer_outlined),
    ];
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: _cardDecoration(context),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const _SectionHeader(
            title: 'Performance Insights',
            subtitle: 'All-time figures from your completed rides',
            icon: Icons.auto_graph_rounded,
          ),
          const SizedBox(height: 14),
          LayoutBuilder(builder: (context, c) {
            final int cols = c.maxWidth >= 700 ? 4 : 2;
            const gap = 10.0;
            final w = (c.maxWidth - gap * (cols - 1)) / cols;
            return Wrap(
              spacing: gap,
              runSpacing: gap,
              children: items.map((d) => SizedBox(width: w, child: _MetricTile(data: d))).toList(),
            );
          }),
        ],
      ),
    );
  }
}

class _InlineEmpty extends StatelessWidget {
  final IconData icon;
  final String title;
  final String message;
  const _InlineEmpty({required this.icon, required this.title, required this.message});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 22, horizontal: 16),
      decoration: BoxDecoration(
        color: _green.withValues(alpha: 0.05),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        children: [
          Icon(icon, size: 34, color: _green.withValues(alpha: 0.7)),
          const SizedBox(height: 10),
          Text(
            title,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 13.5,
              fontWeight: FontWeight.w700,
              color: Theme.of(context).colorScheme.onSurface,
            ),
          ),
          const SizedBox(height: 4),
          Text(message,
              textAlign: TextAlign.center, style: TextStyle(fontSize: 11.5, color: Colors.grey.shade500)),
        ],
      ),
    );
  }
}

class _ChartEmpty extends StatelessWidget {
  final String message;
  const _ChartEmpty({required this.message});

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 150,
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.stacked_bar_chart_rounded, size: 34, color: Colors.grey.shade400),
            const SizedBox(height: 8),
            Text(message, textAlign: TextAlign.center, style: TextStyle(fontSize: 12.5, color: Colors.grey.shade500)),
          ],
        ),
      ),
    );
  }
}

class _Note extends StatelessWidget {
  final String text;
  const _Note(this.text);

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(Icons.info_outline_rounded, size: 15, color: Colors.grey.shade500),
        const SizedBox(width: 6),
        Expanded(child: Text(text, style: TextStyle(fontSize: 11.5, color: Colors.grey.shade600))),
      ],
    );
  }
}
