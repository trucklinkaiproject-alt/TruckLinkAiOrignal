import 'dart:async';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:trucklinkai_orignal/Core/Constants/appColors.dart';
import 'package:trucklinkai_orignal/Core/Theme/brokerThemeCubit.dart';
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

  Widget _buildBadgedIcon(IconData icon, int count) {
    if (count <= 0) return Icon(icon);
    final String label = count > 99 ? '99+' : '$count';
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
    // Module-isolated ThemeScope for Broker Module
    return BrokerThemeScope(
      child: Builder(
        builder: (themedContext) {
          final theme = Theme.of(themedContext);
          final navTheme = theme.bottomNavigationBarTheme;

          // Global rule: Broker badge ONLY on the Drivers tab, reflecting actual pending Driver join requests.
          final int driversBadgeCount = _pendingDriverRequestIds.length;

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
                    const BottomNavigationBarItem(
                      icon: Icon(Icons.home),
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
        },
      ),
    );
  }
}
