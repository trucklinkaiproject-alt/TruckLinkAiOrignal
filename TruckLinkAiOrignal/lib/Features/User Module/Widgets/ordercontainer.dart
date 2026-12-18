import 'package:flutter/material.dart';
import 'package:trucklinkai_orignal/Core/Constants/app_text_styles.dart';
import 'package:trucklinkai_orignal/Core/Theme/hciTokens.dart';
import 'package:trucklinkai_orignal/Core/Widgets/hciComponents.dart';

class OrderContainer extends StatefulWidget {
  const OrderContainer({
    super.key,
    required this.onTap,
    required this.orderNumber,
    required this.pickupLocation,
    required this.dropLocation,
    required this.date,
    required this.status,
    this.vehicleType,
    this.cargoType,
    this.fare,
  });

  final String orderNumber;
  final VoidCallback onTap;
  final String pickupLocation;
  final String dropLocation;
  final String date;
  final String status;
  final String? vehicleType;
  final String? cargoType;
  final String? fare;

  @override
  State<OrderContainer> createState() => _OrderContainerState();
}

class _OrderContainerState extends State<OrderContainer> {
  bool _isHovered = false;

  @override
  Widget build(BuildContext context) {
    final p = HciModulePalette.of(context);
    final width = MediaQuery.of(context).size.width;
    final bool isMobile = width < 600;

    final String cleanPickup = widget.pickupLocation.contains(',')
        ? widget.pickupLocation.split(',').last.trim()
        : widget.pickupLocation.trim();
    final String cleanDrop = widget.dropLocation.contains(',')
        ? widget.dropLocation.split(',').last.trim()
        : widget.dropLocation.trim();

    final BorderRadius cardRadius = BorderRadius.circular(14);

    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        curve: Curves.easeOut,
        width: double.infinity,
        decoration: BoxDecoration(
          color: p.surface,
          borderRadius: cardRadius,
          border: Border.all(
            color: _isHovered ? p.borderStrong : p.border,
          ),
          boxShadow: [
            BoxShadow(
              color: p.shadowColor,
              blurRadius: _isHovered ? 16 : 12,
              offset: Offset(0, _isHovered ? 4 : 2),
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
              if (_isHovered != hovered) setState(() => _isHovered = hovered);
            },
            borderRadius: cardRadius,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Flexible(
                        child: Text(
                          'Order #${widget.orderNumber}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: AppTextStyles.display(
                            size: isMobile ? 13 : 14.5,
                            weight: FontWeight.w700,
                            color: p.textPrimary,
                            tabular: true,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      HciStatusBadge.fromStatus(widget.status),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Icon(
                        Icons.route_rounded,
                        size: 15,
                        color: p.primaryAction,
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          '${cleanPickup.isNotEmpty ? cleanPickup : 'Origin'} → ${cleanDrop.isNotEmpty ? cleanDrop : 'Destination'}',
                          overflow: TextOverflow.ellipsis,
                          style: AppTextStyles.body(
                            size: isMobile ? 13.5 : 14.5,
                            weight: FontWeight.w600,
                            color: p.textPrimary,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Container(
                    padding: const EdgeInsets.only(top: 8),
                    decoration: BoxDecoration(
                      border: Border(top: BorderSide(color: p.border)),
                    ),
                    child: Row(
                      children: [
                        if ((widget.vehicleType ?? '').isNotEmpty ||
                            (widget.cargoType ?? '').isNotEmpty) ...[
                          Expanded(
                            child: Text(
                              [
                                if ((widget.vehicleType ?? '').isNotEmpty)
                                  widget.vehicleType!,
                                if ((widget.cargoType ?? '').isNotEmpty)
                                  widget.cargoType!,
                              ].join(' · '),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: AppTextStyles.body(
                                size: 11.5,
                                color: p.textSecondary,
                                tabular: true,
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Text(
                            (widget.fare ?? '').isNotEmpty
                                ? widget.fare!
                                : widget.date,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: AppTextStyles.body(
                              size: 11.5,
                              weight: FontWeight.w700,
                              color: p.textPrimary,
                              tabular: true,
                            ),
                          ),
                        ] else ...[
                          Icon(
                            Icons.schedule_rounded,
                            size: 13,
                            color: p.textMuted,
                          ),
                          const SizedBox(width: 5),
                          Expanded(
                            child: Text(
                              widget.date,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: AppTextStyles.body(
                                size: 11.5,
                                color: p.textMuted,
                                tabular: true,
                              ),
                            ),
                          ),
                          Icon(
                            Icons.chevron_right_rounded,
                            size: 17,
                            color: p.textMuted,
                          ),
                        ],
                      ],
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
