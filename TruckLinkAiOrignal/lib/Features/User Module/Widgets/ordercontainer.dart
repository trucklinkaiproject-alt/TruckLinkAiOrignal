
import 'package:flutter/material.dart';


class OrderContainer extends StatelessWidget {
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
  Widget build(BuildContext context) {
    Color clr;

    switch (status.toLowerCase()) {
      case "pending":
        clr = Colors.amber;
        break;
      case "in transit":
        clr = Colors.blue;
        break;
      case "cancelled":
        clr = Colors.red;
        break;
      case "rejected":
        clr = Colors.red;
        break;
      case "delivered":
        clr = Colors.green;
        break;
      case "accepted":
        clr = Colors.green;
        break;
      default:
        clr = Colors.grey;
    }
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
    final String cleanPickup = pickupLocation.contains(',')
        ? pickupLocation.split(',').last.trim()
        : pickupLocation.trim();
    final String cleanDrop = dropLocation.contains(',')
        ? dropLocation.split(',').last.trim()
        : dropLocation.trim();

    return InkWell(
      onTap: onTap,
      child: Container(
        margin: const EdgeInsets.only(bottom: 12, left: 5, right: 5),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        width: double.infinity,
        height: containerHeight,
        decoration: BoxDecoration(
        color: theme.cardColor,
        borderRadius: BorderRadius.circular(12),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: isDark ? 0.22 : 0.08),
            spreadRadius: 1,
            blurRadius: 4,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.spaceEvenly,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            "Order #$orderNumber",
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
                  status,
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
            date,
            style: TextStyle(
              color: theme.colorScheme.onSurfaceVariant,
              fontSize: textSize,
            ),
          ),
        ],
      ),)
    );
  }
}
