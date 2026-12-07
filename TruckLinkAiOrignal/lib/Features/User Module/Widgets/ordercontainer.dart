
import 'package:flutter/material.dart';
import 'package:trucklinkai_orignal/Core/Theme/orderStatusColors.dart';


class OrderContainer extends StatefulWidget {
  const OrderContainer({
    super.key,
    required this.onTap,
    required this.orderNumber,
    required this.pickupLocation,
    required this.dropLocation,
    required this.date,
    required this.status,
  });

  final String orderNumber;
  final VoidCallback onTap;
  final String pickupLocation;
  final String dropLocation;
  final String date;
  final String status;

  @override
  State<OrderContainer> createState() => _OrderContainerState();
}

class _OrderContainerState extends State<OrderContainer> {
  bool _isHovered = false;

  @override
  Widget build(BuildContext context) {
    final Color clr = OrderStatusColors.of(context, widget.status);
    final width = MediaQuery.of(context).size.width;

    final bool isMobile = width < 600;
    final bool isTablet = width >= 600 && width < 1000;

    final double containerHeight = isMobile
        ? 90
        : isTablet
        ? 100
        : 115;

    final double titleSize = isMobile
        ? 14
        : isTablet
        ? 16
        : 18;

    final double textSize = isMobile
        ? 12
        : isTablet
        ? 14
        : 16;

    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final String cleanPickup = widget.pickupLocation.contains(',')
        ? widget.pickupLocation.split(',').last.trim()
        : widget.pickupLocation.trim();
    final String cleanDrop = widget.dropLocation.contains(',')
        ? widget.dropLocation.split(',').last.trim()
        : widget.dropLocation.trim();

    final BorderRadius cardRadius = BorderRadius.circular(14);

    return Padding(
      padding: const EdgeInsets.only(bottom: 12, left: 5, right: 5),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        curve: Curves.easeOut,
        width: double.infinity,
        height: containerHeight,
        decoration: BoxDecoration(
          color: theme.cardColor,
          borderRadius: cardRadius,
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(
                alpha: _isHovered
                    ? (isDark ? 0.28 : 0.09)
                    : (isDark ? 0.18 : 0.05),
              ),
              spreadRadius: 0,
              blurRadius: _isHovered ? 10 : 4,
              offset: Offset(0, _isHovered ? 3 : 2),
            ),
          ],
        ),
        child: Material(
          color: Colors.transparent,
          borderRadius: cardRadius,
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: widget.onTap,
            onHover: (hovered) {
              if (_isHovered != hovered) {
                setState(() => _isHovered = hovered);
              }
            },
            borderRadius: cardRadius,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    "Order #${widget.orderNumber}",
                    style: TextStyle(
                      color: theme.colorScheme.onSurface,
                      fontSize: titleSize,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          "${cleanPickup.isNotEmpty ? cleanPickup : 'Origin'} → ${cleanDrop.isNotEmpty ? cleanDrop : 'Destination'}",
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: theme.colorScheme.onSurfaceVariant,
                            fontSize: textSize,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Container(
                        padding: EdgeInsets.symmetric(
                          horizontal: isMobile ? 8 : 12,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(6),
                          color: clr.withValues(alpha: 0.14),
                        ),
                        child: Text(
                          widget.status,
                          style: TextStyle(
                            color: clr,
                            fontWeight: FontWeight.bold,
                            fontSize: isMobile ? 11 : 13,
                          ),
                        ),
                      ),
                    ],
                  ),
                  Text(
                    widget.date,
                    style: TextStyle(
                      color: theme.colorScheme.onSurfaceVariant,
                      fontSize: textSize,
                    ),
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
