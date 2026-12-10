import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:intl/intl.dart';
import 'package:latlong2/latlong.dart';
import 'package:trucklinkai_orignal/Core/Constants/appColors.dart';
import 'package:trucklinkai_orignal/Core/Widgets/backArrowButton.dart';
import 'package:trucklinkai_orignal/Features/Broker%20Module/bloc/brokerDriverNetworkBloc/brokerDriverNetworkCubit.dart';
import 'package:trucklinkai_orignal/Features/Broker%20Module/bloc/brokerDriverNetworkBloc/brokerDriverNetworkState.dart';

/// Live fleet tracking map showing real-time GPS positions of the broker's authorized drivers.
///
/// Eligibility uses the same presence rules as the Broker "My Drivers" screen
/// ([BrokerDriverNetworkCubit.evaluatePresence]): a marker is shown only for an
/// active network driver who is currently Online (fresh heartbeat, not manually
/// offline) AND whose stored GPS fix is itself fresh. Old coordinates left on
/// the Driver document after going offline are never treated as live.
class BrokerFleetLiveMapPage extends StatefulWidget {
  final String? focusDriverId;
  const BrokerFleetLiveMapPage({super.key, this.focusDriverId});

  @override
  State<BrokerFleetLiveMapPage> createState() => _BrokerFleetLiveMapPageState();
}

class _LiveDriver {
  final Map<String, dynamic> data;
  final BrokerDriverPresence presence;
  final bool isSharingLiveGps;
  final double? lat;
  final double? lng;

  const _LiveDriver({
    required this.data,
    required this.presence,
    required this.isSharingLiveGps,
    this.lat,
    this.lng,
  });

  String get id => data['id'].toString();
}

class _BrokerFleetLiveMapPageState extends State<BrokerFleetLiveMapPage> {
  final MapController _mapController = MapController();
  late final BrokerDriverNetworkCubit _networkCubit;
  String? _selectedDriverId;
  bool _hasCenteredOnce = false;

  static const LatLng _defaultCenter = LatLng(31.5204, 74.3587); // Lahore fallback

  @override
  void initState() {
    super.initState();
    _selectedDriverId = widget.focusDriverId;
    // Same merged DriverNetwork + Driver + active-ride listeners (and the 20s
    // stale-heartbeat re-check) that power the Broker "My Drivers" screen.
    _networkCubit = BrokerDriverNetworkCubit()..fetchNetworkDrivers();
  }

  @override
  void dispose() {
    _networkCubit.close();
    super.dispose();
  }

  static DateTime? _parseTimestamp(dynamic value) {
    if (value is Timestamp) return value.toDate();
    if (value is DateTime) return value;
    if (value is int) return DateTime.fromMillisecondsSinceEpoch(value);
    if (value is String) return DateTime.tryParse(value);
    return null;
  }

  static double? _parseCoord(dynamic raw) {
    if (raw is num) return raw.toDouble();
    if (raw == null) return null;
    return double.tryParse(raw.toString());
  }

  String _formatLastUpdate(DateTime? dt) {
    if (dt == null) return 'Never updated';
    final diff = DateTime.now().difference(dt);
    if (diff.inSeconds < 15) return 'Just now';
    if (diff.inSeconds < 60) return '${diff.inSeconds}s ago';
    if (diff.inMinutes < 60) return '${diff.inMinutes}m ago';
    return DateFormat('dd MMM, hh:mm a').format(dt);
  }

  _LiveDriver _evaluate(Map<String, dynamic> d, DateTime now) {
    final presence = BrokerDriverNetworkCubit.evaluatePresence(d, now: now);
    final double? lat = _parseCoord(d['driver_latitude'] ?? d['latitude']);
    final double? lng = _parseCoord(d['driver_longitude'] ?? d['longitude']);
    final DateTime? lastFix = _parseTimestamp(d['last_location_update']);
    final bool freshFix = lastFix != null &&
        now.difference(lastFix) <= BrokerDriverNetworkCubit.heartbeatStaleThreshold;

    final bool sharing = presence.isEmailVerified &&
        presence.isNetworkActive &&
        presence.isOnline &&
        BrokerDriverNetworkCubit.hasValidCoordinates(d) &&
        freshFix &&
        lat != null &&
        lng != null;

    return _LiveDriver(
      data: d,
      presence: presence,
      isSharingLiveGps: sharing,
      lat: lat,
      lng: lng,
    );
  }

  Color _statusColor(_LiveDriver d) {
    if (!d.isSharingLiveGps) return Colors.grey;
    return d.presence.isOnTrip ? Appcolors.primaryBlue : Appcolors.tertiaryGreen;
  }

  String _statusLabel(_LiveDriver d) {
    if (!d.isSharingLiveGps) return 'Offline';
    return d.presence.isOnTrip ? 'On Ride' : 'Online';
  }

  @override
  Widget build(BuildContext context) {
    final String currentBrokerId = FirebaseAuth.instance.currentUser?.uid ?? '';

    return Scaffold(
      backgroundColor: Theme.of(context).scaffoldBackgroundColor,
      body: SafeArea(
        child: currentBrokerId.isEmpty
            ? const Center(child: Text('Please log in as a Broker to view live tracking.'))
            : BlocBuilder<BrokerDriverNetworkCubit, BrokerDriverNetworkState>(
                bloc: _networkCubit,
                builder: (context, state) {
                  final bool isLoading = state is BrokerDriverNetworkInitialState ||
                      state is BrokerDriverNetworkLoadingState;
                  final List<Map<String, dynamic>> rawDrivers =
                      state is BrokerDriverNetworkLoadedState ? state.drivers : const [];

                  final DateTime now = DateTime.now();
                  final List<_LiveDriver> fleet = rawDrivers
                      .map((d) => _evaluate(d, now))
                      .where((d) => d.presence.isEmailVerified && d.presence.isNetworkActive)
                      .toList();
                  final List<_LiveDriver> liveDrivers =
                      fleet.where((d) => d.isSharingLiveGps).toList();

                  _LiveDriver? selectedDriver;
                  if (_selectedDriverId != null) {
                    for (final d in fleet) {
                      if (d.id == _selectedDriverId || d.data['driver_id'] == _selectedDriverId) {
                        selectedDriver = d;
                        break;
                      }
                    }
                  }
                  selectedDriver ??= liveDrivers.isNotEmpty ? liveDrivers.first : null;

                  if (!_hasCenteredOnce && liveDrivers.isNotEmpty) {
                    _hasCenteredOnce = true;
                    final target = (selectedDriver != null && selectedDriver.isSharingLiveGps)
                        ? selectedDriver
                        : liveDrivers.first;
                    WidgetsBinding.instance.addPostFrameCallback((_) {
                      if (mounted) {
                        _mapController.move(LatLng(target.lat!, target.lng!), 13.0);
                      }
                    });
                  }

                  final initialCenter = liveDrivers.isNotEmpty
                      ? LatLng(liveDrivers.first.lat!, liveDrivers.first.lng!)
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
                                    '${liveDrivers.length} of ${fleet.length} fleet drivers sharing live GPS',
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
                                  markers: liveDrivers.map((d) {
                                    final double lat = d.lat!;
                                    final double lng = d.lng!;
                                    final String id = d.id;
                                    final Color c = _statusColor(d);
                                    final bool isSelected = selectedDriver?.id == id;

                                    return Marker(
                                      key: ValueKey('fleet_marker_$id'),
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

                            if (isLoading)
                              const Center(
                                child: CircularProgressIndicator(color: Appcolors.secondaryPurple),
                              ),

                            if (state is BrokerDriverNetworkErrorState || (!isLoading && liveDrivers.isEmpty))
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
                                    state is BrokerDriverNetworkErrorState
                                        ? 'Could not load your fleet right now. Please try again.'
                                        : fleet.isEmpty
                                            ? 'No drivers assigned to your broker network yet.'
                                            : 'No drivers are online and sharing live GPS right now.',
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
                          driver: selectedDriver.data,
                          isSharingLiveGps: selectedDriver.isSharingLiveGps,
                          lastUpdateLabel: _formatLastUpdate(
                            _parseTimestamp(selectedDriver.data['last_location_update']),
                          ),
                          statusColor: _statusColor(selectedDriver),
                          statusLabel: _statusLabel(selectedDriver),
                          onRecenter: () {
                            final d = selectedDriver;
                            if (d != null && d.isSharingLiveGps) {
                              _mapController.move(LatLng(d.lat!, d.lng!), 14.5);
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
  final bool isSharingLiveGps;
  final String lastUpdateLabel;
  final Color statusColor;
  final String statusLabel;
  final VoidCallback onRecenter;

  const _SelectedDriverLiveBar({
    required this.driver,
    required this.isSharingLiveGps,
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
    final double? lat = isSharingLiveGps ? (driver['driver_latitude'] as num?)?.toDouble() : null;
    final double? lng = isSharingLiveGps ? (driver['driver_longitude'] as num?)?.toDouble() : null;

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
                        Flexible(
                          child: Text(
                            name,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w800,
                              color: Theme.of(context).colorScheme.onSurface,
                            ),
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
              Icon(
                isSharingLiveGps ? Icons.place_outlined : Icons.location_off_outlined,
                size: 15,
                color: Colors.grey[600],
              ),
              const SizedBox(width: 5),
              Expanded(
                child: Text(
                  !isSharingLiveGps
                      ? 'Not sharing live location'
                      : (address.isNotEmpty
                          ? address
                          : (lat != null && lng != null
                              ? '${lat.toStringAsFixed(5)}, ${lng.toStringAsFixed(5)}'
                              : 'GPS awaiting fix')),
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
                isSharingLiveGps ? 'Updated: $lastUpdateLabel' : 'Last GPS: $lastUpdateLabel',
                style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600, color: Colors.grey[600]),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
