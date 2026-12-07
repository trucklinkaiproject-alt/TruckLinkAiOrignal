import 'package:flutter/material.dart';

/// Theme-aware lightweight shimmer container for skeleton loading states.
/// Uses a single AnimationController per instance and disposes cleanly.
class ShimmerBox extends StatefulWidget {
  final double? width;
  final double height;
  final BorderRadius borderRadius;
  final BoxShape shape;

  const ShimmerBox({
    super.key,
    this.width,
    required this.height,
    this.borderRadius = const BorderRadius.all(Radius.circular(8)),
    this.shape = BoxShape.rectangle,
  });

  @override
  State<ShimmerBox> createState() => _ShimmerBoxState();
}

class _ShimmerBoxState extends State<ShimmerBox>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1200),
    )..repeat(reverse: true);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final bool isDark = Theme.of(context).brightness == Brightness.dark;
    final Color baseColor =
        isDark ? const Color(0xFF1E293B) : const Color(0xFFE2E8F0);
    final Color highlightColor =
        isDark ? const Color(0xFF334155) : const Color(0xFFF1F5F9);

    return AnimatedBuilder(
      animation: _controller,
      builder: (context, _) {
        final Color color =
            Color.lerp(baseColor, highlightColor, _controller.value) ??
                baseColor;
        return Container(
          width: widget.width,
          height: widget.height,
          decoration: BoxDecoration(
            color: color,
            shape: widget.shape,
            borderRadius:
                widget.shape == BoxShape.circle ? null : widget.borderRadius,
          ),
        );
      },
    );
  }
}

/// Skeleton matching [OrderContainer] dimensions, padding, and internal layout.
class OrderCardSkeleton extends StatelessWidget {
  const OrderCardSkeleton({super.key});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final width = MediaQuery.of(context).size.width;
    final bool isMobile = width < 600;
    final bool isTablet = width >= 600 && width < 1000;
    final double containerHeight = isMobile ? 90 : (isTablet ? 100 : 115);

    return Container(
      margin: const EdgeInsets.only(bottom: 12, left: 5, right: 5),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      width: double.infinity,
      height: containerHeight,
      decoration: BoxDecoration(
        color: theme.cardColor,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: theme.dividerColor.withValues(alpha: 0.4),
        ),
      ),
      child: const Column(
        mainAxisAlignment: MainAxisAlignment.spaceEvenly,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ShimmerBox(width: 110, height: 14),
          Row(
            children: [
              Expanded(child: ShimmerBox(height: 13)),
              SizedBox(width: 14),
              ShimmerBox(
                width: 72,
                height: 22,
                borderRadius: BorderRadius.all(Radius.circular(6)),
              ),
            ],
          ),
          ShimmerBox(width: 90, height: 11),
        ],
      ),
    );
  }
}

/// Scrollable list of [OrderCardSkeleton] items.
class OrderListSkeleton extends StatelessWidget {
  final int count;
  final EdgeInsetsGeometry? padding;

  const OrderListSkeleton({
    super.key,
    this.count = 4,
    this.padding,
  });

  @override
  Widget build(BuildContext context) {
    return ListView.builder(
      physics: const NeverScrollableScrollPhysics(),
      shrinkWrap: true,
      padding: padding ?? const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      itemCount: count,
      itemBuilder: (_, _) => const OrderCardSkeleton(),
    );
  }
}

/// Layout-matched skeleton for Shipper, Broker, and Driver Order Details pages.
class OrderDetailSkeleton extends StatelessWidget {
  const OrderDetailSkeleton({super.key});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final width = MediaQuery.of(context).size.width;
    final bool isMobile = width < 600;
    final double horizontalPadding = isMobile ? 18 : width * 0.12;

    Widget cardShell({required List<Widget> children}) {
      return Container(
        width: double.infinity,
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: theme.cardColor,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: theme.dividerColor.withValues(alpha: 0.35)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: children,
        ),
      );
    }

    return SingleChildScrollView(
      physics: const NeverScrollableScrollPhysics(),
      padding: EdgeInsets.fromLTRB(horizontalPadding, 15, horizontalPadding, 28),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Row(
            children: [
              ShimmerBox(
                width: 42,
                height: 42,
                borderRadius: BorderRadius.all(Radius.circular(14)),
              ),
              Spacer(),
              ShimmerBox(width: 130, height: 18),
              Spacer(),
              SizedBox(width: 42),
            ],
          ),
          const SizedBox(height: 24),
          const ShimmerBox(width: 140, height: 22),
          const SizedBox(height: 8),
          const ShimmerBox(width: 110, height: 13),
          const SizedBox(height: 20),
          cardShell(
            children: const [
              Row(
                children: [
                  ShimmerBox(width: 40, height: 40, shape: BoxShape.circle),
                  SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        ShimmerBox(width: 150, height: 15),
                        SizedBox(height: 6),
                        ShimmerBox(width: 100, height: 12),
                      ],
                    ),
                  ),
                ],
              ),
            ],
          ),
          const SizedBox(height: 16),
          cardShell(
            children: const [
              ShimmerBox(width: 110, height: 12),
              SizedBox(height: 10),
              ShimmerBox(height: 15),
              SizedBox(height: 6),
              ShimmerBox(width: 180, height: 12),
              SizedBox(height: 16),
              ShimmerBox(width: 120, height: 12),
              SizedBox(height: 10),
              ShimmerBox(height: 15),
              SizedBox(height: 6),
              ShimmerBox(width: 170, height: 12),
            ],
          ),
          const SizedBox(height: 16),
          cardShell(
            children: const [
              ShimmerBox(width: 120, height: 14),
              SizedBox(height: 12),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  ShimmerBox(width: 110, height: 13),
                  ShimmerBox(width: 80, height: 13),
                ],
              ),
              SizedBox(height: 10),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  ShimmerBox(width: 90, height: 13),
                  ShimmerBox(width: 70, height: 13),
                ],
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Skeleton for Broker / Driver list cards.
class EntityCardSkeleton extends StatelessWidget {
  const EntityCardSkeleton({super.key});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: theme.cardColor,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: theme.dividerColor.withValues(alpha: 0.35)),
      ),
      child: const Row(
        children: [
          ShimmerBox(width: 50, height: 50, shape: BoxShape.circle),
          SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                ShimmerBox(width: 140, height: 15),
                SizedBox(height: 8),
                ShimmerBox(width: 180, height: 12),
                SizedBox(height: 6),
                ShimmerBox(width: 110, height: 11),
              ],
            ),
          ),
          SizedBox(width: 8),
          ShimmerBox(
            width: 68,
            height: 24,
            borderRadius: BorderRadius.all(Radius.circular(12)),
          ),
        ],
      ),
    );
  }
}

class EntityListSkeleton extends StatelessWidget {
  final int count;
  final EdgeInsetsGeometry? padding;

  const EntityListSkeleton({super.key, this.count = 4, this.padding});

  @override
  Widget build(BuildContext context) {
    return ListView.builder(
      physics: const NeverScrollableScrollPhysics(),
      shrinkWrap: true,
      padding: padding ?? const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
      itemCount: count,
      itemBuilder: (_, _) => const EntityCardSkeleton(),
    );
  }
}

/// Skeleton for Notification / Alert items.
class NotificationListSkeleton extends StatelessWidget {
  final int count;
  const NotificationListSkeleton({super.key, this.count = 5});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return ListView.separated(
      physics: const NeverScrollableScrollPhysics(),
      shrinkWrap: true,
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
      itemCount: count,
      separatorBuilder: (_, _) => const SizedBox(height: 10),
      itemBuilder: (_, _) => Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: theme.cardColor,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: theme.dividerColor.withValues(alpha: 0.35)),
        ),
        child: const Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ShimmerBox(
              width: 40,
              height: 40,
              borderRadius: BorderRadius.all(Radius.circular(12)),
            ),
            SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  ShimmerBox(width: 160, height: 14),
                  SizedBox(height: 7),
                  ShimmerBox(height: 12),
                  SizedBox(height: 5),
                  ShimmerBox(width: 90, height: 10),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
