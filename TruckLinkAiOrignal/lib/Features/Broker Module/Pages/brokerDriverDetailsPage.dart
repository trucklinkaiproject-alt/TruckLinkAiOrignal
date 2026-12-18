import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:intl/intl.dart';
import 'package:latlong2/latlong.dart';
import 'package:trucklinkai_orignal/Core/Constants/appColors.dart';
import 'package:trucklinkai_orignal/Core/Constants/app_text_styles.dart';
import 'package:trucklinkai_orignal/Core/Theme/hciTokens.dart';
import 'package:trucklinkai_orignal/Core/Widgets/hciComponents.dart';
import 'package:trucklinkai_orignal/Features/Broker%20Module/Pages/brokerFleetLiveMapPage.dart';
import 'package:trucklinkai_orignal/Features/Broker%20Module/bloc/brokerDriverNetworkBloc/brokerDriverNetworkCubit.dart';
import 'package:trucklinkai_orignal/Features/User%20Module/Pages/brokerchatpage.dart';

class BrokerDriverDetailsPage extends StatelessWidget {
  final Map<String, dynamic> driverData;

  const BrokerDriverDetailsPage({super.key, required this.driverData});

  void _callDriver(String phoneNumber, BuildContext context) {
    if (phoneNumber.isEmpty || phoneNumber == 'N/A') {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text("Driver phone number not available.")),
      );
      return;
    }
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        title: const Text("Contact Driver", style: TextStyle(fontWeight: FontWeight.w800)),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text("Driver Phone Number:"),
            const SizedBox(height: 8),
            SelectableText(
              phoneNumber,
              style: const TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.w900,
                color: Appcolors.secondaryPurple,
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text("Close"),
          ),
          ElevatedButton.icon(
            style: ElevatedButton.styleFrom(
              backgroundColor: Appcolors.secondaryPurple,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
            ),
            onPressed: () {
              Clipboard.setData(ClipboardData(text: phoneNumber));
              Navigator.pop(ctx);
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(
                  content: Text("Phone number copied to clipboard!"),
                  backgroundColor: Appcolors.tertiaryGreen,
                ),
              );
            },
            icon: const Icon(Icons.copy_rounded, color: Colors.white, size: 16),
            label: const Text("Copy Number", style: TextStyle(color: Colors.white)),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final p = HciModulePalette.of(context);
    final String driverId = (driverData['driver_id'] ?? driverData['driverId'] ?? driverData['id'] ?? '').toString();
    final String currentBrokerId = FirebaseAuth.instance.currentUser?.uid ?? '';

    return Scaffold(
      appBar: const HciAppBar(title: 'Driver profile'),
      body: HciModuleCanvas(
        child: StreamBuilder<DocumentSnapshot>(
          stream: FirebaseFirestore.instance.collection("Driver").doc(driverId).snapshots(),
          builder: (context, snapshot) {
            Map<String, dynamic> liveData = Map<String, dynamic>.from(driverData);
            if (snapshot.hasData && snapshot.data != null && snapshot.data!.exists) {
              liveData = {
                ...liveData,
                ...(snapshot.data!.data() as Map<String, dynamic>? ?? {}),
              };
              if (driverData['has_active_ride'] == true) {
                liveData['has_active_ride'] = true;
              }
            }

            final String name = (liveData['name'] ?? liveData['driver_name'] ?? 'Driver').toString();
            final String email = (liveData['email'] ?? 'Not provided').toString();
            final String phone = (liveData['phone'] ?? liveData['phone_number'] ?? 'N/A').toString();
            final vehicleMap = (liveData['vehicle'] is Map) ? liveData['vehicle'] as Map : null;
            final truckMap = (liveData['truckDetails'] is Map) ? liveData['truckDetails'] as Map : null;

            final rawType = (liveData['vehicle_type'] ??
                    liveData['vehicleType'] ??
                    liveData['truck_type'] ??
                    liveData['truckType'] ??
                    liveData['vehicle'] ??
                    vehicleMap?['type'] ??
                    vehicleMap?['vehicle_type'] ??
                    truckMap?['vehicleType'] ??
                    truckMap?['type'])
                ?.toString()
                .trim();

            final rawNumber = (liveData['vehicle_number'] ??
                    liveData['vehicleNumber'] ??
                    liveData['truck_id'] ??
                    liveData['truckId'] ??
                    liveData['license_plate'] ??
                    liveData['licensePlate'] ??
                    liveData['plate_number'] ??
                    liveData['plateNumber'] ??
                    vehicleMap?['number'] ??
                    vehicleMap?['vehicle_number'] ??
                    truckMap?['vehicleNumber'] ??
                    truckMap?['number'])
                ?.toString()
                .trim();

            final String vehicleType = (rawType != null && rawType.isNotEmpty && rawType.toLowerCase() != 'null') ? rawType : 'Not specified';
            final String vehicleNumber = (rawNumber != null && rawNumber.isNotEmpty && rawNumber.toLowerCase() != 'null') ? rawNumber : 'Not specified';
            final String trailerCapacity = (liveData['capacity'] ?? liveData['vehicle_capacity'] ?? '').toString();

            final double rating = (liveData['rating'] as num?)?.toDouble() ?? (liveData['driver_rating'] as num?)?.toDouble() ?? 5.0;
            final int totalTrips = (liveData['total_trips'] as num?)?.toInt() ?? 0;
            final int completedTrips = (liveData['completed_trips'] as num?)?.toInt() ?? 0;
            final int reviewsCount = (liveData['total_reviews'] as num?)?.toInt() ?? (liveData['reviews'] as num?)?.toInt() ?? 0;

            final presence = BrokerDriverNetworkCubit.evaluatePresence(liveData);
            final String statusLabel = !presence.isEmailVerified
                ? presence.verificationLabel
                : (presence.isOnTrip
                    ? 'On Ride'
                    : (presence.isNetworkActive
                        ? '${presence.presenceLabel} • ${presence.availabilityLabel}'
                        : presence.networkStatusLabel));
            final Color statusColor = !presence.isEmailVerified || !presence.isNetworkActive
                ? Colors.amber[800]!
                : (presence.isOnTrip
                    ? Colors.orange
                    : (presence.isOnline ? Appcolors.tertiaryGreen : Colors.grey));

            final initials = name
                .trim()
                .split(RegExp(r"\s+"))
                .map((e) => e.isNotEmpty ? e[0] : "")
                .take(2)
                .join()
                .toUpperCase();

            return SingleChildScrollView(
              physics: const BouncingScrollPhysics(),
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 30),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // -------- Profile Identity Card --------
                  HciCard(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      children: [
                        Row(
                          children: [
                            Container(
                              width: 56,
                              height: 56,
                              decoration: BoxDecoration(
                                gradient: p.headerGradient,
                                shape: BoxShape.circle,
                              ),
                              alignment: Alignment.center,
                              child: Text(
                                initials.isNotEmpty ? initials : "D",
                                style: AppTextStyles.display(
                                  size: 20,
                                  weight: FontWeight.w900,
                                  color: Colors.white,
                                ),
                              ),
                            ),
                            const SizedBox(width: 14),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    name,
                                    style: AppTextStyles.display(
                                      size: 17,
                                      weight: FontWeight.w800,
                                      color: p.textPrimary,
                                    ),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    '$phone · $vehicleNumber',
                                    style: AppTextStyles.body(
                                      size: 12,
                                      color: p.textSecondary,
                                      tabular: true,
                                    ),
                                  ),
                                  const SizedBox(height: 6),
                                  Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                                    decoration: BoxDecoration(
                                      color: statusColor.withValues(alpha: 0.14),
                                      borderRadius: BorderRadius.circular(20),
                                      border: Border.all(color: statusColor.withValues(alpha: 0.4)),
                                    ),
                                    child: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Container(
                                          width: 7,
                                          height: 7,
                                          decoration: BoxDecoration(
                                            color: statusColor,
                                            shape: BoxShape.circle,
                                          ),
                                        ),
                                        const SizedBox(width: 5),
                                        Text(
                                          statusLabel,
                                          style: TextStyle(
                                            fontSize: 11,
                                            fontWeight: FontWeight.w700,
                                            color: statusColor,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 14),
                        Row(
                          children: [
                            Expanded(
                              child: HciSecondaryButton(
                                label: 'Call',
                                icon: Icons.call_rounded,
                                onPressed: () => _callDriver(phone, context),
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: HciPrimaryButton(
                                label: 'Chat',
                                icon: Icons.chat_bubble_outline_rounded,
                                onPressed: () {
                                  final String chatId = getDeterministicChatId(currentBrokerId, driverId);
                                  Navigator.push(
                                    context,
                                    MaterialPageRoute(
                                      builder: (_) => BrokerChatPage(
                                        chatId: chatId,
                                        receiverId: driverId,
                                        receiverName: name,
                                        receiverRole: 'Driver',
                                        isBrokerMode: true,
                                      ),
                                    ),
                                  );
                                },
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 14),

                  // -------- Stats Strip --------
                  Row(
                    children: [
                      Expanded(
                        child: _StatCard(
                          icon: Icons.star_rounded,
                          iconColor: HciBrand.amber,
                          value: rating > 0 ? rating.toStringAsFixed(1) : "5.0",
                          label: "Rating ($reviewsCount)",
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: _StatCard(
                          icon: Icons.check_circle_rounded,
                          iconColor: HciBrand.mint,
                          value: completedTrips.toString(),
                          label: "Completed",
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: _StatCard(
                          icon: Icons.local_shipping_rounded,
                          iconColor: p.accent,
                          value: totalTrips.toString(),
                          label: "Total Trips",
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 18),

                  // -------- Vehicle Information Card --------
                  Text(
                    "Vehicle Details",
                    style: AppTextStyles.display(
                      size: 15.5,
                      weight: FontWeight.w800,
                      color: p.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 10),
                  HciCard(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      children: [
                        _vehicleInfoRow(Icons.directions_bus_rounded, "Vehicle Type", vehicleType),
                        Divider(height: 20, thickness: 0.8, color: p.border),
                        _vehicleInfoRow(Icons.pin_rounded, "Vehicle Registration #", vehicleNumber),
                        if (trailerCapacity.isNotEmpty) ...[
                          Divider(height: 20, thickness: 0.8, color: p.border),
                          _vehicleInfoRow(Icons.scale_rounded, "Load Capacity", "$trailerCapacity kg"),
                        ],
                        Divider(height: 20, thickness: 0.8, color: p.border),
                        _vehicleInfoRow(
                          Icons.my_location_rounded,
                          "Live GPS Location",
                          (liveData['driver_latitude'] is num &&
                                  liveData['driver_longitude'] is num)
                              ? "${(liveData['driver_latitude'] as num).toStringAsFixed(5)}, ${(liveData['driver_longitude'] as num).toStringAsFixed(5)}"
                              : "Awaiting driver live GPS",
                        ),
                        if ((liveData['current_address'] ?? '').toString().trim().isNotEmpty) ...[
                          Divider(height: 20, thickness: 0.8, color: p.border),
                          _vehicleInfoRow(
                            Icons.place_outlined,
                            "Current Address",
                            liveData['current_address'].toString(),
                          ),
                        ],
                        if (liveData['last_location_update'] is Timestamp) ...[
                          Divider(height: 20, thickness: 0.8, color: p.border),
                          _vehicleInfoRow(
                            Icons.access_time_rounded,
                            "Last GPS Update",
                            DateFormat('dd MMM yyyy, hh:mm:ss a').format(
                              (liveData['last_location_update'] as Timestamp).toDate(),
                            ),
                          ),
                        ],
                        Divider(height: 20, thickness: 0.8, color: p.border),
                        _vehicleInfoRow(Icons.badge_outlined, "Driver ID", driverId.isNotEmpty ? driverId : "N/A"),
                        Divider(height: 20, thickness: 0.8, color: p.border),
                        _vehicleInfoRow(Icons.email_outlined, "Email", email),
                      ],
                    ),
                  ),
                      if (liveData['driver_latitude'] is num &&
                          liveData['driver_longitude'] is num) ...[
                        const SizedBox(height: 18),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text(
                              "Live Location Map",
                              style: TextStyle(
                                fontSize: 16,
                                fontWeight: FontWeight.w800,
                                color: Theme.of(context).colorScheme.onSurface,
                              ),
                            ),
                            TextButton.icon(
                              onPressed: () {
                                Navigator.push(
                                  context,
                                  MaterialPageRoute(
                                    builder: (_) => BrokerFleetLiveMapPage(focusDriverId: driverId),
                                  ),
                                );
                              },
                              icon: const Icon(Icons.open_in_full_rounded, size: 16),
                              label: const Text("Full Fleet Map"),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        ClipRRect(
                          borderRadius: BorderRadius.circular(18),
                          child: SizedBox(
                            height: 210,
                            width: double.infinity,
                            child: FlutterMap(
                              key: ValueKey('driver_map_${(liveData['driver_latitude'] as num).toStringAsFixed(5)}_${(liveData['driver_longitude'] as num).toStringAsFixed(5)}'),
                              options: MapOptions(
                                initialCenter: LatLng(
                                  (liveData['driver_latitude'] as num).toDouble(),
                                  (liveData['driver_longitude'] as num).toDouble(),
                                ),
                                initialZoom: 14.0,
                              ),
                              children: [
                                TileLayer(
                                  urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                                  userAgentPackageName: 'com.trucklinkai.app',
                                  maxNativeZoom: 18,
                                  maxZoom: 19,
                                ),
                                MarkerLayer(
                                  markers: [
                                    Marker(
                                      point: LatLng(
                                        (liveData['driver_latitude'] as num).toDouble(),
                                        (liveData['driver_longitude'] as num).toDouble(),
                                      ),
                                      width: 46,
                                      height: 46,
                                      child: Container(
                                        decoration: BoxDecoration(
                                          color: Appcolors.tertiaryGreen,
                                          shape: BoxShape.circle,
                                          border: Border.all(color: Colors.white, width: 3),
                                          boxShadow: [
                                            BoxShadow(
                                              color: Appcolors.tertiaryGreen.withValues(alpha: 0.4),
                                              blurRadius: 8,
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
                                  ],
                                ),
                              ],
                            ),
                          ),
                        ),
                      ],
                      const SizedBox(height: 24),

                      // -------- Driver Reviews Stream --------
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text(
                            "Customer & Broker Reviews",
                            style: TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w800,
                              color: Theme.of(context).colorScheme.onSurface,
                            ),
                          ),
                          StreamBuilder<QuerySnapshot>(
                            stream: FirebaseFirestore.instance
                                .collection("Driver")
                                .doc(driverId)
                                .collection("Reviews")
                                .snapshots(),
                            builder: (context, revSnap) {
                              final count = revSnap.data?.docs.length ?? 0;
                              return Container(
                                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                                decoration: BoxDecoration(
                                  color: Appcolors.secondaryPurple.withValues(alpha: 0.12),
                                  borderRadius: BorderRadius.circular(10),
                                ),
                                child: Text(
                                  "$count Total",
                                  style: const TextStyle(
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w800,
                                    color: Appcolors.secondaryPurple,
                                  ),
                                ),
                              );
                            },
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),

                      StreamBuilder<QuerySnapshot>(
                        stream: FirebaseFirestore.instance
                            .collection("Driver")
                            .doc(driverId)
                            .collection("Reviews")
                            .orderBy('created_at', descending: true)
                            .snapshots(),
                        builder: (context, reviewSnapshot) {
                          if (reviewSnapshot.connectionState == ConnectionState.waiting) {
                            return const Center(
                              child: Padding(
                                padding: EdgeInsets.all(20),
                                child: CircularProgressIndicator(color: Appcolors.secondaryPurple),
                              ),
                            );
                          }

                          final docs = reviewSnapshot.data?.docs ?? [];
                          if (docs.isEmpty) {
                            return Container(
                              width: double.infinity,
                              padding: const EdgeInsets.all(22),
                              decoration: BoxDecoration(
                                color: Theme.of(context).cardColor,
                                borderRadius: BorderRadius.circular(18),
                                boxShadow: [
                                  BoxShadow(
                                    color: Colors.black.withValues(alpha: 0.04),
                                    blurRadius: 10,
                                    offset: const Offset(0, 3),
                                  ),
                                ],
                              ),
                              child: Column(
                                children: [
                                  Icon(Icons.rate_review_outlined, size: 36, color: Colors.grey[400]),
                                  const SizedBox(height: 8),
                                  Text(
                                    "No reviews yet for this driver",
                                    style: TextStyle(
                                      fontSize: 13.5,
                                      fontWeight: FontWeight.w700,
                                      color: Colors.grey[600],
                                    ),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    "Reviews submitted after completed deliveries will appear here.",
                                    textAlign: TextAlign.center,
                                    style: TextStyle(fontSize: 12, color: Colors.grey[400]),
                                  ),
                                ],
                              ),
                            );
                          }

                          return ListView.separated(
                            shrinkWrap: true,
                            physics: const NeverScrollableScrollPhysics(),
                            itemCount: docs.length,
                            separatorBuilder: (_, _) => const SizedBox(height: 10),
                            itemBuilder: (context, index) {
                              final rData = docs[index].data() as Map<String, dynamic>;
                              final String reviewerId =
                                  (rData['reviewer_id'] ?? rData['reviewerId'] ?? '').toString().trim();
                              final String rawReviewerName = (rData['reviewer_name'] ?? '').toString().trim();
                              final String reviewerRole = (rData['reviewer_role'] ?? 'User').toString().toUpperCase();
                              final bool needsLookup = rawReviewerName.isEmpty ||
                                  rawReviewerName.toLowerCase() == 'verified shipper' ||
                                  rawReviewerName.toLowerCase() == 'verified customer' ||
                                  rawReviewerName == reviewerId ||
                                  rawReviewerName.contains('@');

                              if (!needsLookup) {
                                return _DriverReviewTile(
                                  reviewerName: rawReviewerName,
                                  reviewerRole: reviewerRole,
                                  rData: rData,
                                );
                              }

                              return FutureBuilder<DocumentSnapshot<Map<String, dynamic>>>(
                                future: reviewerId.isNotEmpty
                                    ? FirebaseFirestore.instance.collection('User').doc(reviewerId).get()
                                    : null,
                                builder: (context, uSnap) {
                                  String resolved = 'Former Shipper';
                                  if (uSnap.hasData && uSnap.data!.exists) {
                                    final u = uSnap.data!.data() ?? {};
                                    for (final c in [u['name'], u['full_name'], u['username'], u['userName']]) {
                                      final s = (c ?? '').toString().trim();
                                      if (s.isNotEmpty && s.toLowerCase() != 'null' && !s.contains('@') && s != reviewerId) {
                                        resolved = s;
                                        break;
                                      }
                                    }
                                  } else if (uSnap.connectionState == ConnectionState.waiting) {
                                    resolved = 'Shipper';
                                  }
                                  return _DriverReviewTile(
                                    reviewerName: resolved,
                                    reviewerRole: reviewerRole,
                                    rData: rData,
                                  );
                                },
                              );
                            },
                          );
                        },
                      ),
                    ],
                  ),
                );
          },
        ),
      ),
    );
  }

  Widget _vehicleInfoRow(IconData icon, String title, String value) {
    return Builder(
      builder: (context) {
        final p = HciModulePalette.of(context);
        return Row(
          children: [
            Icon(icon, size: 19, color: p.accent),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: AppTextStyles.body(size: 11.5, color: p.textMuted),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    value,
                    style: AppTextStyles.display(
                      size: 13.5,
                      weight: FontWeight.w700,
                      color: p.textPrimary,
                    ),
                  ),
                ],
              ),
            ),
          ],
        );
      },
    );
  }
}

class _StatCard extends StatelessWidget {
  final IconData icon;
  final Color iconColor;
  final String value;
  final String label;

  const _StatCard({
    required this.icon,
    required this.iconColor,
    required this.value,
    required this.label,
  });

  @override
  Widget build(BuildContext context) {
    final p = HciModulePalette.of(context);
    return HciCard(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 13),
      child: Column(
        children: [
          Icon(icon, size: 20, color: iconColor),
          const SizedBox(height: 5),
          Text(
            value,
            style: AppTextStyles.display(
              size: 15,
              weight: FontWeight.w800,
              color: p.textPrimary,
              tabular: true,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            label,
            textAlign: TextAlign.center,
            style: AppTextStyles.body(size: 10.5, color: p.textMuted),
          ),
        ],
      ),
    );
  }
}

class _DriverReviewTile extends StatelessWidget {
  final String reviewerName;
  final String reviewerRole;
  final Map<String, dynamic> rData;

  const _DriverReviewTile({
    required this.reviewerName,
    required this.reviewerRole,
    required this.rData,
  });

  @override
  Widget build(BuildContext context) {
    final double revRating = (rData['rating'] as num?)?.toDouble() ?? 5.0;
    final String comment = (rData['comment'] ?? '').toString();
    final String orderId = (rData['order_id'] ?? '').toString();

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Theme.of(context).cardColor,
        borderRadius: BorderRadius.circular(18),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.03),
            blurRadius: 8,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              CircleAvatar(
                radius: 16,
                backgroundColor: Appcolors.secondaryPurple.withValues(alpha: 0.12),
                child: Text(
                  reviewerName.isNotEmpty ? reviewerName[0].toUpperCase() : "S",
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w800,
                    color: Appcolors.secondaryPurple,
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      reviewerName,
                      style: TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w800,
                        color: Theme.of(context).colorScheme.onSurface,
                      ),
                    ),
                    Text(
                      "$reviewerRole${orderId.isNotEmpty ? ' • Order #$orderId' : ''}",
                      style: TextStyle(fontSize: 11, color: Colors.grey[500]),
                    ),
                  ],
                ),
              ),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: List.generate(5, (sIdx) {
                  return Icon(
                    sIdx < revRating.round() ? Icons.star_rounded : Icons.star_outline_rounded,
                    size: 16,
                    color: Colors.amber[700],
                  );
                }),
              ),
            ],
          ),
          if (comment.isNotEmpty) ...[
            const SizedBox(height: 8),
            Text(
              comment,
              style: TextStyle(
                fontSize: 12.5,
                color: Colors.grey[800],
                height: 1.35,
              ),
            ),
          ],
        ],
      ),
    );
  }
}
