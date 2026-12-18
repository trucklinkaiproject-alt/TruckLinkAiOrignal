import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:trucklinkai_orignal/Core/Constants/app_text_styles.dart';
import 'package:trucklinkai_orignal/Core/Theme/hciTokens.dart';
import 'package:trucklinkai_orignal/Core/Widgets/appSkeleton.dart';
import 'package:trucklinkai_orignal/Core/Services/notificationNavigationService.dart';
import 'package:trucklinkai_orignal/Core/Services/notificationService.dart';
import 'package:trucklinkai_orignal/Core/Widgets/hciComponents.dart';

class BrokerAlertPage extends StatefulWidget {
  const BrokerAlertPage({super.key});

  @override
  State<BrokerAlertPage> createState() => _BrokerAlertPageState();
}

class _BrokerAlertPageState extends State<BrokerAlertPage> {
  final FirebaseFirestore _firestore = FirebaseFirestore.instance;
  final FirebaseAuth _auth = FirebaseAuth.instance;
  bool _isClearing = false;
  Stream<QuerySnapshot>? _notificationStream;

  @override
  void initState() {
    super.initState();
    final String? brokerId = _auth.currentUser?.uid;
    if (brokerId != null && brokerId.isNotEmpty) {
      _notificationStream = _firestore
          .collection("Broker")
          .doc(brokerId)
          .collection("Notifications")
          .orderBy("timestamp", descending: true)
          .limit(50)
          .snapshots();
    }
  }

  Future<void> _markAllAsRead(List<QueryDocumentSnapshot> docs) async {
    final String? brokerId = _auth.currentUser?.uid;
    if (brokerId == null || brokerId.isEmpty) return;

    await NotificationService().markAllAsRead(
      collectionName: "Broker",
      uid: brokerId,
      existingDocs: docs,
    );
  }

  Future<void> _clearAllNotifications(List<QueryDocumentSnapshot> docs) async {
    if (_isClearing) return;
    final String? brokerId = _auth.currentUser?.uid;
    if (brokerId == null || brokerId.isEmpty || docs.isEmpty) return;

    final bool? confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        title: const Text(
          "Clear All Notifications",
          style: TextStyle(fontWeight: FontWeight.w800, fontSize: 17),
        ),
        content: Text(
          "Are you sure you want to permanently clear all notifications for your broker account?",
          style: TextStyle(fontSize: 13.5, color: Theme.of(context).colorScheme.onSurface),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text("Cancel", style: TextStyle(color: Colors.grey, fontWeight: FontWeight.w600)),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: Colors.redAccent,
              elevation: 0,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
            ),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text("Clear All", style: TextStyle(color: Colors.white, fontWeight: FontWeight.w700)),
          ),
        ],
      ),
    );

    if (confirmed != true) return;

    setState(() {
      _isClearing = true;
    });

    try {
      await NotificationService().clearAllNotifications(
        collectionName: "Broker",
        uid: brokerId,
        existingDocs: docs,
      );

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text("All notifications cleared."),
            backgroundColor: HciBrand.indigo,
            duration: Duration(seconds: 2),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text("Failed to clear notifications: $e"),
            backgroundColor: Colors.redAccent,
          ),
        );
      }
    } finally {
      if (mounted) {
        setState(() {
          _isClearing = false;
        });
      }
    }
  }

  IconData _getIconForType(String typeStr) {
    switch (typeStr.toLowerCase()) {
      case 'new_request':
      case 'request':
        return Icons.mark_email_unread_outlined;
      case 'request_accepted':
      case 'broker_accepted':
      case 'quote_accepted':
        return Icons.verified_outlined;
      case 'quote_rejected':
      case 'driver_rejected':
      case 'driver_offer_rejected':
        return Icons.cancel_outlined;
      case 'driver_assigned':
      case 'driver_offer':
        return Icons.person_pin_circle_outlined;
      case 'driver_accepted':
      case 'driver_offer_accepted':
        return Icons.badge_outlined;
      case 'ride_started':
        return Icons.local_shipping_outlined;
      case 'cargo_picked_up':
      case 'driver_at_pickup':
      case 'driver_at_drop':
        return Icons.location_on_outlined;
      case 'order_completed':
        return Icons.check_circle_outline_rounded;
      case 'new_review':
      case 'review':
        return Icons.star_rate_rounded;
      case 'chat':
        return Icons.chat_bubble_outline_rounded;
      default:
        return Icons.notifications_none_rounded;
    }
  }

  Color _getColorForType(String typeStr) {
    switch (typeStr.toLowerCase()) {
      case 'new_request':
      case 'request':
      case 'new_review':
      case 'review':
        return HciBrand.indigo;
      case 'driver_accepted':
      case 'driver_offer_accepted':
      case 'driver_at_pickup':
      case 'driver_at_drop':
      case 'cargo_picked_up':
      case 'request_accepted':
      case 'quote_accepted':
      case 'order_completed':
        return HciBrand.mint;
      case 'quote_rejected':
      case 'driver_rejected':
      case 'driver_offer_rejected':
        return HciBrand.coral;
      case 'ride_started':
      case 'driver_assigned':
      case 'chat':
        return HciBrand.blue;
      default:
        return Colors.blueGrey;
    }
  }

  String _formatTimestamp(dynamic timestamp) {
    if (timestamp == null) return "Just now";
    if (timestamp is Timestamp) {
      final date = timestamp.toDate();
      final now = DateTime.now();
      final diff = now.difference(date);
      if (diff.inMinutes < 1) return "Just now";
      if (diff.inMinutes < 60) return "${diff.inMinutes}m ago";
      if (diff.inHours < 24) return "${diff.inHours}h ago";
      return "${date.day}/${date.month}/${date.year}";
    }
    return timestamp.toString();
  }

  @override
  Widget build(BuildContext context) {
    final p = HciModulePalette.of(context);
    final String? brokerId = _auth.currentUser?.uid;

    if (brokerId == null || brokerId.isEmpty) {
      return const Scaffold(
        appBar: HciAppBar(title: 'Alerts'),
        body: HciModuleCanvas(
          child: _BrokerEmptyAlertState(
            message: "Please log in to view broker notifications.",
          ),
        ),
      );
    }

    return StreamBuilder<QuerySnapshot>(
      stream: _notificationStream ?? const Stream.empty(),
      builder: (context, snapshot) {
        final docs = snapshot.data?.docs ?? [];
        final bool hasUnread =
            docs.any((d) => (d.data() as Map<String, dynamic>)['is_read'] != true);

        return Scaffold(
          appBar: HciAppBar(
            title: 'Alerts',
            actions: [
              if (hasUnread)
                Padding(
                  padding: const EdgeInsets.only(right: 6),
                  child: HciHeaderPill(
                    onTap: () => _markAllAsRead(docs),
                    child: const Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.done_all_rounded, size: 15, color: Colors.white),
                        SizedBox(width: 4),
                        Text(
                          'Mark Read',
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: 11.5,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              if (docs.isNotEmpty)
                HciHeaderPill(
                  onTap: _isClearing ? null : () => _clearAllNotifications(docs),
                  child: _isClearing
                      ? const SizedBox(
                          width: 14,
                          height: 14,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: Colors.white,
                          ),
                        )
                      : const Text(
                          'Clear',
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: 11.5,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                ),
            ],
          ),
          body: HciModuleCanvas(
            child: (snapshot.connectionState == ConnectionState.waiting && !snapshot.hasData)
                ? const NotificationListSkeleton(count: 5)
                : docs.isEmpty
                    ? const _BrokerEmptyAlertState()
                    : ListView.separated(
                        padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
                        itemCount: docs.length,
                        separatorBuilder: (_, _) => const SizedBox(height: 10),
                        itemBuilder: (context, index) {
                          final data = docs[index].data() as Map<String, dynamic>;
                          final String id = docs[index].id;
                          final String title = (data['title'] ?? 'Broker Notification').toString();
                          final String subtitle = (data['body'] ?? data['subtitle'] ?? '').toString();
                          final String time = _formatTimestamp(data['timestamp'] ?? data['created_at']);
                          final String typeStr = (data['type'] ?? 'system').toString();
                          final bool isRead = data['is_read'] == true;

                          final Color color = _getColorForType(typeStr);
                          final IconData icon = _getIconForType(typeStr);

                          return HciCard(
                            padding: const EdgeInsets.all(14),
                            borderColor: !isRead ? p.accent.withValues(alpha: 0.45) : p.border,
                            onTap: () {
                              if (!isRead) {
                                NotificationService().markAsRead(
                                  collectionName: "Broker",
                                  uid: brokerId,
                                  notificationId: id,
                                );
                              }
                              NotificationNavigationService().handleNotificationTap(data);
                            },
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Container(
                                  width: 40,
                                  height: 40,
                                  decoration: BoxDecoration(
                                    color: color.withValues(alpha: 0.14),
                                    borderRadius: BorderRadius.circular(11),
                                  ),
                                  child: Icon(icon, color: color, size: 20),
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Row(
                                        children: [
                                          Expanded(
                                            child: Text(
                                              title,
                                              style: AppTextStyles.display(
                                                size: 14,
                                                weight: isRead ? FontWeight.w600 : FontWeight.w800,
                                                color: p.textPrimary,
                                              ),
                                            ),
                                          ),
                                          if (!isRead)
                                            Container(
                                              width: 8,
                                              height: 8,
                                              margin: const EdgeInsets.only(left: 8),
                                              decoration: BoxDecoration(
                                                color: p.accent,
                                                shape: BoxShape.circle,
                                              ),
                                            ),
                                        ],
                                      ),
                                      const SizedBox(height: 4),
                                      Text(
                                        subtitle,
                                        style: AppTextStyles.body(
                                          size: 12.5,
                                          color: p.textSecondary,
                                          height: 1.35,
                                        ),
                                      ),
                                      const SizedBox(height: 6),
                                      Text(
                                        time,
                                        style: AppTextStyles.body(
                                          size: 11,
                                          weight: FontWeight.w600,
                                          color: p.textMuted,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          );
                        },
                      ),
          ),
        );
      },
    );
  }
}

class _BrokerEmptyAlertState extends StatelessWidget {
  final String? message;
  const _BrokerEmptyAlertState({this.message});

  @override
  Widget build(BuildContext context) {
    final p = HciModulePalette.of(context);
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 80,
              height: 80,
              decoration: BoxDecoration(
                color: p.accentSoft,
                shape: BoxShape.circle,
              ),
              child: Icon(
                Icons.notifications_none_rounded,
                size: 36,
                color: p.accent,
              ),
            ),
            const SizedBox(height: 18),
            Text(
              "No Notifications",
              style: AppTextStyles.display(
                size: 17,
                weight: FontWeight.w800,
                color: p.textPrimary,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              message ?? "You're all caught up! Real-time alerts on requests, trips, and driver assignments will appear here.",
              textAlign: TextAlign.center,
              style: AppTextStyles.body(
                size: 13,
                color: p.textSecondary,
                height: 1.4,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
