import 'dart:async';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:trucklinkai_orignal/Core/Theme/brokerThemeCubit.dart';
import 'package:trucklinkai_orignal/Core/Widgets/hciComponents.dart';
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
  Set<String> _pendingDriverRequestIds = {};

  final List<Widget> _pages = const [
    BrokerHomePage(),
    BrokerOrderPage(),
    BrokerDriversNetworkPage(),
    BrokerProfilePage(),
  ];

  @override
  void initState() {
    super.initState();
    final uid = FirebaseAuth.instance.currentUser?.uid;
    if (uid != null && uid.isNotEmpty) {
      _subscribePendingDriverRequests(uid);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          context.read<BrokerThemeCubit>().loadTheme(uid: uid);
        }
      });
    }
  }

  void _subscribePendingDriverRequests(String brokerId) {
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
  }

  @override
  void dispose() {
    _driverRequestsSub?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // Module-isolated ThemeScope for Broker Module
    return BrokerThemeScope(
      child: Builder(
        builder: (themedContext) {
          final int driversBadgeCount = _pendingDriverRequestIds.length;
          return Scaffold(
            body: _pages[_currentIndex],
            bottomNavigationBar: HciBottomNavBar(
              currentIndex: _currentIndex,
              onTap: (index) => setState(() => _currentIndex = index),
              items: [
                const HciNavItem(
                  icon: Icons.home_outlined,
                  activeIcon: Icons.home_rounded,
                  label: 'Dashboard',
                ),
                const HciNavItem(
                  icon: Icons.receipt_long_outlined,
                  activeIcon: Icons.receipt_long_rounded,
                  label: 'Orders',
                ),
                HciNavItem(
                  icon: Icons.local_shipping_outlined,
                  activeIcon: Icons.local_shipping_rounded,
                  label: 'Drivers',
                  badgeCount: driversBadgeCount,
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
