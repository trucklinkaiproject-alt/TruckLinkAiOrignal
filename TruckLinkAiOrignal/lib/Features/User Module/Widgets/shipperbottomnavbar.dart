import 'dart:async';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:trucklinkai_orignal/Core/Theme/themeCubit.dart';
import 'package:trucklinkai_orignal/Core/Widgets/hciComponents.dart';
import 'package:trucklinkai_orignal/Features/User%20Module/Pages/createorderpage.dart';
import 'package:trucklinkai_orignal/Features/User%20Module/Pages/shipperalertpage.dart';
import 'package:trucklinkai_orignal/Features/User%20Module/Pages/shipperhomePage.dart';
import 'package:trucklinkai_orignal/Features/User%20Module/Pages/shipperorderpage.dart';
import 'package:trucklinkai_orignal/Features/User%20Module/Pages/shipperprofilepage.dart';

class ShipperBottomNavBar extends StatefulWidget {
  const ShipperBottomNavBar({super.key});

  @override
  State<ShipperBottomNavBar> createState() => _ShipperBottomNavBarState();
}

class _ShipperBottomNavBarState extends State<ShipperBottomNavBar> {
  int _currentIndex = 0;

  StreamSubscription<QuerySnapshot<Map<String, dynamic>>>? _notificationsSub;
  Set<String> _unreadAlertIds = {};

  final List<Widget> _pages = const [
    ShipperHomePage(),
    ShipperOrderPage(),
    CreateOrderPage(),
    ShipperAlertPage(),
    ShipperProfilePage(),
  ];

  @override
  void initState() {
    super.initState();
    final uid = FirebaseAuth.instance.currentUser?.uid;
    if (uid != null && uid.isNotEmpty) {
      _subscribeUnreadAlerts(uid);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          context.read<ThemeCubit>().loadTheme(uid: uid);
        }
      });
    }
  }

  void _subscribeUnreadAlerts(String userId) {
    _notificationsSub?.cancel();
    _notificationsSub = FirebaseFirestore.instance
        .collection('User')
        .doc(userId)
        .collection('Notifications')
        .where('is_read', isEqualTo: false)
        .snapshots()
        .listen(
      (snap) {
        if (!mounted) return;
        final Set<String> unread = {};
        for (final doc in snap.docs) {
          final data = doc.data();
          if (data['isRead'] == true || data['is_read'] == true) continue;
          unread.add(doc.id);
        }
        setState(() {
          _unreadAlertIds = unread;
        });
      },
      onError: (_) {},
    );
  }

  @override
  void dispose() {
    _notificationsSub?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // Module-isolated ThemeScope strictly for User/Shipper Module
    return UserThemeScope(
      child: Builder(
        builder: (themedContext) {
          final int unreadAlertsCount = _unreadAlertIds.length;
          return Scaffold(
            body: _pages[_currentIndex],
            bottomNavigationBar: HciBottomNavBar(
              currentIndex: _currentIndex,
              onTap: (index) => setState(() => _currentIndex = index),
              items: [
                const HciNavItem(
                  icon: Icons.home_outlined,
                  activeIcon: Icons.home_rounded,
                  label: 'Home',
                ),
                const HciNavItem(
                  icon: Icons.inventory_2_outlined,
                  activeIcon: Icons.inventory_2_rounded,
                  label: 'Orders',
                ),
                const HciNavItem(
                  icon: Icons.add_box_outlined,
                  activeIcon: Icons.add_box_rounded,
                  label: 'Book',
                ),
                HciNavItem(
                  icon: Icons.notifications_none_rounded,
                  activeIcon: Icons.notifications_rounded,
                  label: 'Alerts',
                  badgeCount: unreadAlertsCount,
                ),
                const HciNavItem(
                  icon: Icons.person_outline_rounded,
                  activeIcon: Icons.person_rounded,
                  label: 'Account',
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}
