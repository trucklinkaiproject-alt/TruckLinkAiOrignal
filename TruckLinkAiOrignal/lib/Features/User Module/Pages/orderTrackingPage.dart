import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:trucklinkai_orignal/Core/Constants/app_text_styles.dart';
import 'package:trucklinkai_orignal/Core/Theme/hciTokens.dart';
import 'package:trucklinkai_orignal/Core/Widgets/hciComponents.dart';
import 'package:trucklinkai_orignal/Features/Driver%20Module/bloc/driverLocationBloc/driverLocationCubit.dart';
import 'package:trucklinkai_orignal/Features/Driver%20Module/bloc/driverLocationBloc/driverLocationState.dart';

class OrderTrackingPage extends StatefulWidget {
  final Map<String, dynamic> orderStatusDetail;
  const OrderTrackingPage({super.key, required this.orderStatusDetail});

  @override
  State<OrderTrackingPage> createState() => _OrderTrackingPageState();
}

class _OrderTrackingPageState extends State<OrderTrackingPage> {
  final MapController _mapController = MapController();

  @override
  void dispose() {
    _mapController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final initialData = widget.orderStatusDetail;
    final String orderId = (initialData["order_id"] ?? initialData["orderId"] ?? initialData["id"] ?? initialData["orderNo"] ?? "").toString();
    final String orderNo = (initialData["order_no"] ?? initialData["orderNo"] ?? orderId).toString();

    final p = HciModulePalette.of(context);
    return Scaffold(
      appBar: HciAppBar(
        title: 'Live Tracking',
        subtitle: 'Order #$orderNo',
      ),
      body: HciModuleCanvas(
        child: StreamBuilder<DocumentSnapshot>(
          // Listen in real-time to Order updates
          stream: orderId.isNotEmpty
              ? FirebaseFirestore.instance.collection("Orders").doc(orderId).snapshots()
              : const Stream.empty(),
          builder: (context, snapshot) {
            Map<String, dynamic> order = Map.from(initialData);
            if (snapshot.hasData && snapshot.data != null && snapshot.data!.exists && snapshot.data!.data() != null) {
              order.addAll(snapshot.data!.data() as Map<String, dynamic>);
            }

            final String rawStatus = (order["status"] ?? "pending").toString().toLowerCase();
            final String pickupCity = (order["pickupCity"] ?? order["pickup_city"] ?? "Pickup").toString();
            final String dropCity = (order["dropCity"] ?? order["drop_city"] ?? "Drop").toString();
            final String driverName = (order["assigned_driver_name"] ?? order["driver_name"] ?? "Assigned Driver").toString();
            final String driverPhone = (order["assigned_driver_phone"] ?? order["driver_phone"] ?? "N/A").toString();

            final num? rawLat = order["driver_latitude"] ?? order["latitude"];
            final num? rawLng = order["driver_longitude"] ?? order["longitude"];
            final double? driverLat = rawLat?.toDouble();
            final double? driverLng = rawLng?.toDouble();
            final bool hasDriverGps = driverLat != null && driverLng != null && (driverLat != 0.0 || driverLng != 0.0);

            // Pickup & Drop coordinates if available, otherwise fallback to reasonable regional defaults
            final double pLat = (order["pickup_lat"] ?? order["pickupLatitude"] ?? order["pickupLat"] as num?)?.toDouble() ?? 33.6844;
            final double pLng = (order["pickup_lng"] ?? order["pickupLongitude"] ?? order["pickupLng"] as num?)?.toDouble() ?? 73.0479;
            final double dLat = (order["drop_lat"] ?? order["dropLatitude"] ?? order["dropLat"] as num?)?.toDouble() ?? 31.5204;
            final double dLng = (order["drop_lng"] ?? order["dropLongitude"] ?? order["dropLng"] as num?)?.toDouble() ?? 74.3587;


            final LatLng driverLocation = hasDriverGps ? LatLng(driverLat, driverLng) : LatLng(pLat, pLng);
            final LatLng pickupLocation = LatLng(pLat, pLng);
            final LatLng dropLocation = LatLng(dLat, dLng);

            // Status stage checks
            final bool isAccepted = rawStatus == 'accepted_by_driver' || rawStatus == 'accepted';
            final bool isInTransit = rawStatus == 'in_transit' || rawStatus == 'in_progress' || rawStatus == 'arrived_at_pickup' || rawStatus == 'heading_to_drop';
            final bool isCompleted = rawStatus == 'completed' || rawStatus == 'delivered';
            final String vehicleLabel = (order["vehicleType"] ?? order["vehicle_type"] ?? "Truck").toString();
            final String vehicleNum = (order["vehicleNumber"] ?? order["vehicle_number"] ?? "").toString();

            final double remKm = hasDriverGps
                ? const Distance().as(LengthUnit.Kilometer, driverLocation, dropLocation)
                : const Distance().as(LengthUnit.Kilometer, pickupLocation, dropLocation);

            void openTimelineSheet() {
              showModalBottomSheet(
                context: context,
                backgroundColor: p.surface,
                shape: const RoundedRectangleBorder(
                  borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
                ),
                builder: (sheetCtx) => Padding(
                  padding: const EdgeInsets.fromLTRB(20, 14, 20, 24),
                  child: SingleChildScrollView(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Center(
                          child: Container(
                            width: 38,
                            height: 4,
                            decoration: BoxDecoration(
                              color: p.borderStrong,
                              borderRadius: BorderRadius.circular(999),
                            ),
                          ),
                        ),
                        const SizedBox(height: 14),
                        Text(
                          'Shipment Progress',
                          style: AppTextStyles.display(size: 16, weight: FontWeight.w800, color: p.textPrimary),
                        ),
                        const SizedBox(height: 14),
                        _TimelineTile(
                          title: 'Request Created & Pending',
                          subtitle: 'Broker and driver assignment initiated',
                          isCompleted: true,
                          isLast: false,
                        ),
                        _TimelineTile(
                          title: 'Driver Assigned & Accepted',
                          subtitle: '$driverName confirmed shipment assignment',
                          isCompleted: isAccepted || isInTransit || isCompleted,
                          isLast: false,
                          highlight: isAccepted,
                        ),
                        _TimelineTile(
                          title: 'In Transit to Pickup',
                          subtitle: 'Driver started ride towards $pickupCity',
                          isCompleted: isInTransit || isCompleted,
                          isLast: false,
                          highlight: isInTransit && order['ride_phase'] != 'heading_to_drop',
                        ),
                        _TimelineTile(
                          title: 'Cargo Picked Up & On Route',
                          subtitle: 'Travelling to $dropCity',
                          isCompleted: order['ride_phase'] == 'heading_to_drop' || isCompleted,
                          isLast: false,
                          highlight: order['ride_phase'] == 'heading_to_drop' && !isCompleted,
                        ),
                        _TimelineTile(
                          title: 'Delivered & Completed',
                          subtitle: isCompleted ? 'Delivery successfully confirmed' : 'Awaiting destination drop completion',
                          isCompleted: isCompleted,
                          isLast: true,
                          highlight: isCompleted,
                        ),
                      ],
                    ),
                  ),
                ),
              );
            }

            return Column(
              children: [
                // ── Full-bleed Map matching HTML `shipper_tracking` ──
                Expanded(
                  child: Stack(
                    children: [
                      FlutterMap(
                        mapController: _mapController,
                        options: MapOptions(
                          initialCenter: driverLocation,
                          initialZoom: 13.0,
                          minZoom: 4.5,
                          maxZoom: 18.5,
                          cameraConstraint: CameraConstraint.containCenter(
                            bounds: LatLngBounds(
                              const LatLng(-85.0, -180.0),
                              const LatLng(85.0, 180.0),
                            ),
                          ),
                          interactionOptions: const InteractionOptions(
                            flags: InteractiveFlag.all & ~InteractiveFlag.rotate,
                          ),
                        ),
                        children: [
                          TileLayer(
                            urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                            userAgentPackageName: 'com.trucklinkai.app',
                            maxNativeZoom: 18,
                            maxZoom: 19,
                            minZoom: 1,
                            keepBuffer: 1,
                            panBuffer: 0,
                            errorTileCallback: (tile, error, stackTrace) {
                              debugPrint('Tracking tile error: $error');
                            },
                          ),
                          const SimpleAttributionWidget(
                            source: Text('© OpenStreetMap contributors'),
                          ),
                          BlocBuilder<DriverLocationCubit, DriverLocationState>(
                            builder: (context, locState) {
                              final double? effectiveLat = driverLat ?? locState.latitude;
                              final double? effectiveLng = driverLng ?? locState.longitude;
                              final bool showDriverMarker = effectiveLat != null &&
                                  effectiveLng != null &&
                                  (effectiveLat != 0.0 || effectiveLng != 0.0) &&
                                  !isCompleted;
                              final LatLng effectiveDriverLocation = showDriverMarker
                                  ? LatLng(effectiveLat, effectiveLng)
                                  : driverLocation;

                              return Stack(
                                children: [
                                  PolylineLayer(
                                    polylines: [
                                      Polyline(
                                        points: showDriverMarker
                                            ? [pickupLocation, effectiveDriverLocation, dropLocation]
                                            : [pickupLocation, dropLocation],
                                        strokeWidth: 4.0,
                                        color: HciBrand.blue.withValues(alpha: 0.85),
                                      ),
                                    ],
                                  ),
                                  MarkerLayer(
                                    markers: [
                                      Marker(
                                        point: pickupLocation,
                                        width: 40,
                                        height: 40,
                                        child: Container(
                                          decoration: BoxDecoration(
                                            color: HciBrand.navy,
                                            shape: BoxShape.circle,
                                            border: Border.all(color: Colors.white, width: 2.5),
                                            boxShadow: [
                                              BoxShadow(
                                                color: Colors.black.withValues(alpha: 0.2),
                                                blurRadius: 6,
                                              ),
                                            ],
                                          ),
                                          child: const Icon(Icons.store_rounded, color: Colors.white, size: 20),
                                        ),
                                      ),
                                      Marker(
                                        point: dropLocation,
                                        width: 40,
                                        height: 40,
                                        child: Container(
                                          decoration: BoxDecoration(
                                            color: HciBrand.blue,
                                            shape: BoxShape.circle,
                                            border: Border.all(color: Colors.white, width: 2.5),
                                            boxShadow: [
                                              BoxShadow(
                                                color: Colors.black.withValues(alpha: 0.2),
                                                blurRadius: 6,
                                              ),
                                            ],
                                          ),
                                          child: const Icon(Icons.location_on_rounded, color: Colors.white, size: 20),
                                        ),
                                      ),
                                      if (showDriverMarker)
                                        Marker(
                                          point: effectiveDriverLocation,
                                          width: 46,
                                          height: 46,
                                          child: Container(
                                            decoration: BoxDecoration(
                                              color: HciBrand.mint,
                                              shape: BoxShape.circle,
                                              border: Border.all(color: Colors.white, width: 3),
                                              boxShadow: [
                                                BoxShadow(
                                                  color: HciBrand.mint.withValues(alpha: 0.45),
                                                  blurRadius: 10,
                                                  spreadRadius: 2,
                                                ),
                                              ],
                                            ),
                                            child: const Icon(Icons.local_shipping_rounded, color: Colors.white, size: 22),
                                          ),
                                        ),
                                    ],
                                  ),
                                ],
                              );
                            },
                          ),
                        ],
                      ),
                      Positioned(
                        right: 12,
                        bottom: 12,
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            FloatingActionButton.small(
                              heroTag: 'tracking_zoom_in_btn',
                              backgroundColor: p.surface,
                              foregroundColor: p.accent,
                              elevation: 3,
                              onPressed: () {
                                final z = _mapController.camera.zoom;
                                if (z < 18.5) {
                                  _mapController.move(_mapController.camera.center, (z + 1.0).clamp(4.5, 18.5));
                                }
                              },
                              child: const Icon(Icons.add, size: 18),
                            ),
                            const SizedBox(height: 6),
                            FloatingActionButton.small(
                              heroTag: 'tracking_zoom_out_btn',
                              backgroundColor: p.surface,
                              foregroundColor: p.accent,
                              elevation: 3,
                              onPressed: () {
                                final z = _mapController.camera.zoom;
                                if (z > 4.5) {
                                  _mapController.move(_mapController.camera.center, (z - 1.0).clamp(4.5, 18.5));
                                }
                              },
                              child: const Icon(Icons.remove, size: 18),
                            ),
                            const SizedBox(height: 6),
                            FloatingActionButton.small(
                              heroTag: 'recenter_btn',
                              backgroundColor: p.surface,
                              foregroundColor: p.accent,
                              elevation: 3,
                              onPressed: () {
                                _mapController.move(hasDriverGps && !isCompleted ? driverLocation : pickupLocation, 14);
                              },
                              child: const Icon(Icons.my_location_rounded, size: 18),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),

                // ── Docked Bottom Tracking Panel matching HTML lines 1484-1502 ──
                Container(
                  padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
                  decoration: BoxDecoration(
                    color: p.surface,
                    border: Border(top: BorderSide(color: p.border)),
                  ),
                  child: SafeArea(
                    top: false,
                    child: HciResponsiveContainer(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      isCompleted
                                          ? 'DELIVERED · COMPLETED'
                                          : isInTransit
                                              ? 'IN TRANSIT · ON ROUTE'
                                              : 'DISPATCH · ACTIVE',
                                      style: AppTextStyles.display(
                                        size: 11,
                                        weight: FontWeight.w700,
                                        color: p.accent,
                                      ),
                                    ),
                                    const SizedBox(height: 2),
                                    Text.rich(
                                      TextSpan(
                                        children: [
                                          TextSpan(
                                            text: '$pickupCity → $dropCity ',
                                            style: AppTextStyles.display(
                                              size: 15,
                                              weight: FontWeight.w800,
                                              color: p.textPrimary,
                                            ),
                                          ),
                                          if (!isCompleted)
                                            TextSpan(
                                              text: '(${remKm.toStringAsFixed(0)} km)',
                                              style: AppTextStyles.body(
                                                size: 12,
                                                color: p.textMuted,
                                                tabular: true,
                                              ),
                                            ),
                                        ],
                                      ),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(width: 8),
                              HciStatusBadge(
                                label: hasDriverGps ? 'GPS live' : 'Pending GPS',
                                tone: hasDriverGps ? HciBadgeTone.ok : HciBadgeTone.warn,
                                pulseDot: hasDriverGps && !isCompleted,
                              ),
                            ],
                          ),
                          const SizedBox(height: 12),
                          Container(
                            padding: const EdgeInsets.only(top: 12),
                            decoration: BoxDecoration(
                              border: Border(top: BorderSide(color: p.border)),
                            ),
                            child: Row(
                              children: [
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        driverName,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: AppTextStyles.display(
                                          size: 13.5,
                                          weight: FontWeight.w700,
                                          color: p.textPrimary,
                                        ),
                                      ),
                                      Text(
                                        vehicleNum.isNotEmpty
                                            ? '$vehicleLabel · $vehicleNum'
                                            : vehicleLabel,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: AppTextStyles.body(
                                          size: 11.5,
                                          color: p.textMuted,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                HciSecondaryButton(
                                  label: 'Timeline',
                                  fullWidth: false,
                                  height: 38,
                                  onPressed: openTimelineSheet,
                                ),
                                const SizedBox(width: 8),
                                HciPrimaryButton(
                                  label: 'Contact',
                                  icon: Icons.phone_outlined,
                                  fullWidth: false,
                                  height: 38,
                                  onPressed: () {
                                    Clipboard.setData(ClipboardData(text: driverPhone));
                                    ScaffoldMessenger.of(context).showSnackBar(
                                      SnackBar(
                                        content: Text('Driver contact copied: $driverPhone'),
                                        backgroundColor: p.accent,
                                      ),
                                    );
                                  },
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

class _TimelineTile extends StatelessWidget {
  final String title;
  final String subtitle;
  final bool isCompleted;
  final bool isLast;
  final bool highlight;

  const _TimelineTile({
    required this.title,
    required this.subtitle,
    required this.isCompleted,
    required this.isLast,
    this.highlight = false,
  });

  @override
  Widget build(BuildContext context) {
    final p = HciModulePalette.of(context);
    final Color activeColor = p.accent;
    final Color inactiveColor = p.border;

    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Column(
            children: [
              Container(
                width: 22,
                height: 22,
                decoration: BoxDecoration(
                  color: isCompleted ? activeColor : p.chip,
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: isCompleted ? activeColor : inactiveColor,
                    width: 2,
                  ),
                  boxShadow: highlight
                      ? [
                          BoxShadow(
                            color: activeColor.withValues(alpha: 0.3),
                            blurRadius: 8,
                            spreadRadius: 1,
                          ),
                        ]
                      : null,
                ),
                child: Center(
                  child: isCompleted
                      ? const Icon(Icons.check, size: 13, color: Colors.white)
                      : null,
                ),
              ),
              if (!isLast)
                Expanded(
                  child: Container(
                    width: 3,
                    margin: const EdgeInsets.symmetric(vertical: 2),
                    decoration: BoxDecoration(
                      color: isCompleted ? activeColor : inactiveColor,
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.only(bottom: 20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: AppTextStyles.display(
                      size: 13.5,
                      weight: highlight ? FontWeight.w800 : FontWeight.w600,
                      color: highlight
                          ? activeColor
                          : isCompleted
                              ? p.textPrimary
                              : p.textMuted,
                    ),
                  ),
                  if (subtitle.isNotEmpty) ...[
                    const SizedBox(height: 3),
                    Text(
                      subtitle,
                      style: AppTextStyles.body(size: 12, color: p.textSecondary),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}