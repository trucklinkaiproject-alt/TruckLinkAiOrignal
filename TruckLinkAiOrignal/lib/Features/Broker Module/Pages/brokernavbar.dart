import 'dart:async';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:trucklinkai_orignal/Core/Constants/appColors.dart';
import 'package:trucklinkai_orignal/Core/Theme/themeCubit.dart';
import 'package:trucklinkai_orignal/Features/Broker%20Module/Pages/brokerDriverNetworkPage.dart';
import 'package:trucklinkai_orignal/Features/Broker%20Module/Pages/brokerHomePage.dart';
import 'package:trucklinkai_orignal/Features/Broker%20Module/Pages/brokerOrderPage.dart';
import 'package:trucklinkai_orignal/Features/Broker%20Module/Pages/brokerProfilePage.dart';

class BrokerBottomNavBar extends StatefulWidget {
  const BrokerBottomNavBar({super.key});

  @override
  State<BrokerBottomNavBar> createState() => _BrokerBottomNavBarState();
}

class _BrokerBottomNavBarState extends State<BrokerBottomNavBar> {
  int _currentIndex = 0;

  StreamSubscription<QuerySnapshot<Map<String, dynamic>>>? _driverRequestsSub;
  StreamSubscription<QuerySnapshot<Map<String, dynamic>>>? _notificationsSub;

  Set<String> _pendingDriverRequestIds = {};
  Set<String> _unreadDriverNotifIds = {};
  Set<String> _unreadDriverActionIds = {};

  final List<Widget> _pages = const [
    BrokerHomePage(),
    BrokerOrderPage(),
    BrokerDriversNetworkPage(),
    BrokerProfilePage(),
  ];

  static const Set<String> _driverNetworkNotifTypes = {
    'driver_join_request',
    'new_driver_request',
    'driver_left_network',
  };

  static const Set<String> _driverHomeNotifTypes = {
    'driver_join_request',
    'new_driver_request',
    'driver_left_network',
    'driver_accepted',
    'driver_rejected',
    'driver_assigned',
    'driver_arrived',
    'trip_completed',
  };

  @override
  void initState() {
    super.initState();
    final uid = FirebaseAuth.instance.currentUser?.uid;
    if (uid != null && uid.isNotEmpty) {
      _subscribeBadges(uid);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          context.read<ThemeCubit>().loadTheme(uid: uid);
        }
      });
    }
  }

  void _subscribeBadges(String brokerId) {
    _driverRequestsSub?.cancel();
    _driverRequestsSub = FirebaseFirestore.instance
        .collection('Broker')
        .doc(brokerId)
        .collection('DriverRequests')
        .where('status', whereIn: ['pending', 'requested'])
        .snapshots()
        .listen((snap) {
      if (!mounted) return;
      setState(() {
        _pendingDriverRequestIds = snap.docs.map((d) => d.id).toSet();
      });
    }, onError: (_) {});

    _notificationsSub?.cancel();
    _notificationsSub = FirebaseFirestore.instance
        .collection('Broker')
        .doc(brokerId)
        .collection('Notifications')
        .where('is_read', isEqualTo: false)
        .snapshots()
        .listen((snap) {
      if (!mounted) return;
      final Set<String> driverNetIds = {};
      final Set<String> driverHomeIds = {};
      for (final doc in snap.docs) {
        final data = doc.data();
        if (data['isRead'] == true || data['is_read'] == true) continue;
        final type = (data['type'] ?? '').toString().trim().toLowerCase();
        final senderRole = (data['sender_role'] ?? '').toString().trim().toLowerCase();
        final title = (data['title'] ?? '').toString().trim().toLowerCase();

        final bool isDriverNet = _driverNetworkNotifTypes.contains(type) ||
            title.contains('join request') ||
            title.contains('broker network');
        final bool isDriverRelated = isDriverNet ||
            _driverHomeNotifTypes.contains(type) ||
            senderRole == 'driver' ||
            title.contains('driver');

        if (isDriverNet) {
          driverNetIds.add(doc.id);
        }
        if (isDriverRelated) {
          driverHomeIds.add(doc.id);
        }
      }
      setState(() {
        _unreadDriverNotifIds = driverNetIds;
        _unreadDriverActionIds = driverHomeIds;
      });
    }, onError: (_) {});
  }

  @override
  void dispose() {
    _driverRequestsSub?.cancel();
    _notificationsSub?.cancel();
    super.dispose();
  }

  Widget _buildBadgedIcon(IconData icon, int count) {
    if (count <= 0) return Icon(icon);
    final String label = count > 9 ? '9+' : '$count';
    return Stack(
      clipBehavior: Clip.none,
      children: [
        Icon(icon),
        Positioned(
          right: -7,
          top: -4,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
            constraints: const BoxConstraints(minWidth: 16, minHeight: 16),
            decoration: BoxDecoration(
              color: Colors.redAccent,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(
                color: Theme.of(context).cardColor,
                width: 1.2,
              ),
            ),
            child: Center(
              child: Text(
                label,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 9.5,
                  fontWeight: FontWeight.w800,
                  height: 1.1,
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final navTheme = theme.bottomNavigationBarTheme;

    final int driversBadgeCount =
        {..._pendingDriverRequestIds, ..._unreadDriverNotifIds}.length;
    final int homeBadgeCount =
        {..._pendingDriverRequestIds, ..._unreadDriverActionIds}.length;

    return Scaffold(
      body: _pages[_currentIndex],
      bottomNavigationBar: Theme(
        data: theme.copyWith(
          splashColor: Colors.transparent,
          highlightColor: Colors.transparent,
        ),
        child: SizedBox(
          height: 65,
          child: BottomNavigationBar(
            currentIndex: _currentIndex,
            onTap: (index) {
              setState(() {
                _currentIndex = index;
              });
            },
            items: [
              BottomNavigationBarItem(
                icon: _buildBadgedIcon(Icons.home, homeBadgeCount),
                label: "Dashboard",
              ),
              const BottomNavigationBarItem(
                icon: Icon(Icons.list),
                label: "Orders",
              ),
              BottomNavigationBarItem(
                icon: _buildBadgedIcon(Icons.drive_eta_rounded, driversBadgeCount),
                label: "Drivers",
              ),
              const BottomNavigationBarItem(
                icon: Icon(Icons.person_outline),
                label: "Profile",
              ),
            ],
            iconSize: 25,
            selectedItemColor: Appcolors.secondaryPurple,
            unselectedItemColor:
                navTheme.unselectedItemColor ?? theme.colorScheme.onSurfaceVariant,
            selectedLabelStyle: const TextStyle(
              color: Appcolors.secondaryPurple,
              fontWeight: FontWeight.bold,
              fontSize: 12,
            ),
            unselectedLabelStyle: TextStyle(
              color: navTheme.unselectedItemColor ?? theme.colorScheme.onSurfaceVariant,
              fontSize: 11,
            ),
            showUnselectedLabels: true,
            backgroundColor: navTheme.backgroundColor ?? theme.cardColor,
            elevation: 4,
            type: BottomNavigationBarType.fixed,
            enableFeedback: false,
          ),
        ),
      ),
    );
  }
}
