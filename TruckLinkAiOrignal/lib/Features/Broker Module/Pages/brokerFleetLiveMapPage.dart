import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:intl/intl.dart';
import 'package:latlong2/latlong.dart';
import 'package:trucklinkai_orignal/Core/Constants/appColors.dart';
import 'package:trucklinkai_orignal/Core/Widgets/backArrowButton.dart';

/// Live fleet tracking map showing real-time GPS positions of the broker's authorized drivers.
class BrokerFleetLiveMapPage extends StatefulWidget {
  final String? focusDriverId;
  const BrokerFleetLiveMapPage({super.key, this.focusDriverId});

  @override
  State<BrokerFleetLiveMapPage> createState() => _BrokerFleetLiveMapPageState();
}

class _BrokerFleetLiveMapPageState extends State<BrokerFleetLiveMapPage> {
  final MapController _mapController = MapController();
  String? _selectedDriverId;
  bool _hasCenteredOnce = false;

  static const LatLng _defaultCenter = LatLng(31.5204, 74.3587); // Lahore fallback

  @override
  void initState() {
    super.initState();
    _selectedDriverId = widget.focusDriverId;
  }

  DateTime? _parseTimestamp(dynamic value) {
    if (value is Timestamp) return value.toDate();
    if (value is DateTime) return value;
    if (value is String) return DateTime.tryParse(value);
    return null;
  }

  String _formatLastUpdate(DateTime? dt) {
    if (dt == null) return 'Never updated';
    final diff = DateTime.now().difference(dt);
    if (diff.inSeconds < 15) return 'Just now';
    if (diff.inSeconds < 60) return '${diff.inSeconds}s ago';
    if (diff.inMinutes < 60) return '${diff.inMinutes}m ago';
    return DateFormat('dd MMM, hh:mm a').format(dt);
  }

  Color _statusColor(String status) {
    switch (status.toLowerCase()) {
      case 'on_ride':
      case 'in_transit':
        return Appcolors.primaryBlue;
      case 'online':
      case 'active':
        return Appcolors.tertiaryGreen;
      default:
        return Colors.grey;
    }
  }

  String _statusLabel(String status) {
    switch (status.toLowerCase()) {
      case 'on_ride':
      case 'in_transit':
        return 'On Trip';
      case 'online':
      case 'active':
        return 'Online';
      default:
        return 'Offline';
    }
  }

  @override
  Widget build(BuildContext context) {
    final String currentBrokerId = FirebaseAuth.instance.currentUser?.uid ?? '';

    return Scaffold(
      backgroundColor: Theme.of(context).scaffoldBackgroundColor,
      body: SafeArea(
        child: currentBrokerId.isEmpty
            ? const Center(child: Text('Please log in as a Broker to view live tracking.'))
            : StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
                stream: FirebaseFirestore.instance
                    .collection('Driver')
                    .where('broker_id', isEqualTo: currentBrokerId)
                    .snapshots(),
                builder: (context, snapshot) {
                  final docs = snapshot.data?.docs ?? [];
                  final List<Map<String, dynamic>> drivers = docs.map((d) {
                    final m = Map<String, dynamic>.from(d.data());
                    m['id'] = d.id;
                    return m;
                  }).toList();

                  final List<Map<String, dynamic>> mappableDrivers = drivers.where((d) {
                    final lat = (d['driver_latitude'] ?? d['latitude'] as num?)?.toDouble();
                    final lng = (d['driver_longitude'] ?? d['longitude'] as num?)?.toDouble();
                    return lat != null && lng != null && (lat != 0.0 || lng != 0.0);
                  }).toList();

                  Map<String, dynamic>? selectedDriver;
                  if (_selectedDriverId != null) {
                    selectedDriver = drivers.cast<Map<String, dynamic>?>().firstWhere(
                          (d) => d?['id'] == _selectedDriverId || d?['driver_id'] == _selectedDriverId,
                          orElse: () => null,
                        );
                  }
                  selectedDriver ??= mappableDrivers.isNotEmpty
                      ? mappableDrivers.first
                      : (drivers.isNotEmpty ? drivers.first : null);

                  if (!_hasCenteredOnce && mappableDrivers.isNotEmpty) {
                    _hasCenteredOnce = true;
                    final target = selectedDriver ?? mappableDrivers.first;
                    final tLat = (target['driver_latitude'] ?? target['latitude'] as num?)?.toDouble();
                    final tLng = (target['driver_longitude'] ?? target['longitude'] as num?)?.toDouble();
                    if (tLat != null && tLng != null) {
                      WidgetsBinding.instance.addPostFrameCallback((_) {
                        if (mounted) {
                          _mapController.move(LatLng(tLat, tLng), 13.0);
                        }
                      });
                    }
                  }

                  final initialCenter = mappableDrivers.isNotEmpty
                      ? LatLng(
                          (mappableDrivers.first['driver_latitude'] as num).toDouble(),
                          (mappableDrivers.first['driver_longitude'] as num).toDouble(),
                        )
                      : _defaultCenter;

                  return Column(
                    children: [
                      // Header
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 14, 16, 12),
                        child: Row(
                          children: [
                            BackArrowButton(onTap: () => Navigator.pop(context)),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    'Live Fleet GPS Tracking',
                                    style: TextStyle(
                                      fontSize: 18,
                                      fontWeight: FontWeight.w800,
                                      color: Theme.of(context).colorScheme.onSurface,
                                    ),
                                  ),
                                  Text(
                                    '${mappableDrivers.length} of ${drivers.length} fleet drivers sharing live GPS',
                                    style: TextStyle(
                                      fontSize: 12,
                                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                                      fontWeight: FontWeight.w500,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                              decoration: BoxDecoration(
                                color: Appcolors.tertiaryGreen.withValues(alpha: 0.12),
                                borderRadius: BorderRadius.circular(16),
                              ),
                              child: const Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(Icons.sensors_rounded, size: 14, color: Appcolors.tertiaryGreen),
                                  SizedBox(width: 4),
                                  Text(
                                    'LIVE',
                                    style: TextStyle(
                                      fontSize: 11,
                                      fontWeight: FontWeight.w800,
                                      color: Appcolors.tertiaryGreen,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),

                      // Map Area
                      Expanded(
                        child: Stack(
                          children: [
                            FlutterMap(
                              mapController: _mapController,
                              options: MapOptions(
                                initialCenter: initialCenter,
                                initialZoom: 12.5,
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
                                  minZoom: 2,
                                ),
                                const SimpleAttributionWidget(
                                  source: Text('© OpenStreetMap contributors'),
                                ),
                                MarkerLayer(
                                  markers: mappableDrivers.map((d) {
                                    final double lat = (d['driver_latitude'] as num).toDouble();
                                    final double lng = (d['driver_longitude'] as num).toDouble();
                                    final String id = d['id'].toString();
                                    final String avail = (d['availability_status'] ?? d['status'] ?? 'offline').toString();
                                    final Color c = _statusColor(avail);
                                    final bool isSelected = selectedDriver?['id'] == id;

                                    return Marker(
                                      point: LatLng(lat, lng),
                                      width: isSelected ? 54 : 44,
                                      height: isSelected ? 54 : 44,
                                      child: GestureDetector(
                                        onTap: () {
                                          setState(() => _selectedDriverId = id);
                                          _mapController.move(LatLng(lat, lng), 14.5);
                                        },
                                        child: Container(
                                          decoration: BoxDecoration(
                                            color: c,
                                            shape: BoxShape.circle,
                                            border: Border.all(
                                              color: Colors.white,
                                              width: isSelected ? 3.5 : 2.5,
                                            ),
                                            boxShadow: [
                                              BoxShadow(
                                                color: c.withValues(alpha: 0.45),
                                                blurRadius: isSelected ? 12 : 6,
                                              ),
                                            ],
                                          ),
                                          child: const Icon(
                                            Icons.local_shipping_rounded,
                                            color: Colors.white,
                                            size: 22,
                                          ),
                                        ),
                                      ),
                                    );
                                  }).toList(),
                                ),
                              ],
                            ),

                            if (snapshot.connectionState == ConnectionState.waiting && docs.isEmpty)
                              const Center(
                                child: CircularProgressIndicator(color: Appcolors.secondaryPurple),
                              ),

                            if (mappableDrivers.isEmpty && snapshot.connectionState != ConnectionState.waiting)
                              Positioned(
                                top: 16,
                                left: 16,
                                right: 16,
                                child: Container(
                                  padding: const EdgeInsets.all(14),
                                  decoration: BoxDecoration(
                                    color: Theme.of(context).cardColor,
                                    borderRadius: BorderRadius.circular(14),
                                    boxShadow: [
                                      BoxShadow(
                                        color: Colors.black.withValues(alpha: 0.08),
                                        blurRadius: 10,
                                      ),
                                    ],
                                  ),
                                  child: Text(
                                    drivers.isEmpty
                                        ? 'No drivers assigned to your broker network yet.'
                                        : 'Waiting for your drivers to share their GPS signal.',
                                    style: TextStyle(
                                      fontSize: 13,
                                      fontWeight: FontWeight.w600,
                                      color: Theme.of(context).colorScheme.onSurface,
                                    ),
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),

                      // Selected Driver Details Bottom Bar
                      if (selectedDriver != null)
                        _SelectedDriverLiveBar(
                          driver: selectedDriver,
                          lastUpdateLabel: _formatLastUpdate(
                            _parseTimestamp(selectedDriver['last_location_update'] ?? selectedDriver['updated_at']),
                          ),
                          statusColor: _statusColor(
                            (selectedDriver['availability_status'] ?? selectedDriver['status'] ?? 'offline').toString(),
                          ),
                          statusLabel: _statusLabel(
                            (selectedDriver['availability_status'] ?? selectedDriver['status'] ?? 'offline').toString(),
                          ),
                          onRecenter: () {
                            final lat = (selectedDriver?['driver_latitude'] as num?)?.toDouble();
                            final lng = (selectedDriver?['driver_longitude'] as num?)?.toDouble();
                            if (lat != null && lng != null) {
                              _mapController.move(LatLng(lat, lng), 14.5);
                            }
                          },
                        ),
                    ],
                  );
                },
              ),
      ),
    );
  }
}

class _SelectedDriverLiveBar extends StatelessWidget {
  final Map<String, dynamic> driver;
  final String lastUpdateLabel;
  final Color statusColor;
  final String statusLabel;
  final VoidCallback onRecenter;

  const _SelectedDriverLiveBar({
    required this.driver,
    required this.lastUpdateLabel,
    required this.statusColor,
    required this.statusLabel,
    required this.onRecenter,
  });

  @override
  Widget build(BuildContext context) {
    final String name = (driver['driver_name'] ?? driver['name'] ?? 'Driver').toString();
    final String vehicleType = (driver['vehicle_type'] ?? driver['vehicleType'] ?? 'Vehicle N/A').toString();
    final String vehicleNumber = (driver['vehicle_number'] ?? driver['vehicleNumber'] ?? '').toString();
    final String address = (driver['current_address'] ?? '').toString().trim();
    final double? lat = (driver['driver_latitude'] as num?)?.toDouble();
    final double? lng = (driver['driver_longitude'] as num?)?.toDouble();

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
      decoration: BoxDecoration(
        color: Theme.of(context).cardColor,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(22)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.08),
            blurRadius: 12,
            offset: const Offset(0, -3),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Text(
                          name,
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w800,
                            color: Theme.of(context).colorScheme.onSurface,
                          ),
                        ),
                        const SizedBox(width: 8),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
                          decoration: BoxDecoration(
                            color: statusColor.withValues(alpha: 0.12),
                            borderRadius: BorderRadius.circular(14),
                          ),
                          child: Text(
                            statusLabel,
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                              color: statusColor,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 3),
                    Text(
                      vehicleNumber.isNotEmpty ? '$vehicleType • $vehicleNumber' : vehicleType,
                      style: TextStyle(fontSize: 12.5, color: Colors.grey[600], fontWeight: FontWeight.w600),
                    ),
                  ],
                ),
              ),
              if (lat != null && lng != null)
                IconButton(
                  onPressed: onRecenter,
                  icon: const Icon(Icons.my_location_rounded, color: Appcolors.primaryBlue),
                  tooltip: 'Center on driver',
                ),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Icon(Icons.place_outlined, size: 15, color: Colors.grey[600]),
              const SizedBox(width: 5),
              Expanded(
                child: Text(
                  address.isNotEmpty
                      ? address
                      : (lat != null && lng != null
                          ? '${lat.toStringAsFixed(5)}, ${lng.toStringAsFixed(5)}'
                          : 'GPS awaiting fix'),
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                    color: Theme.of(context).colorScheme.onSurface,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              if (lat != null && lng != null)
                Text(
                  'GPS: ${lat.toStringAsFixed(5)}, ${lng.toStringAsFixed(5)}',
                  style: TextStyle(fontSize: 11.5, color: Colors.grey[500]),
                ),
              Text(
                'Updated: $lastUpdateLabel',
                style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600, color: Colors.grey[600]),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

