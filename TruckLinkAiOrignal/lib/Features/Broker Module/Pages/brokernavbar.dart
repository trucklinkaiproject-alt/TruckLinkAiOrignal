import 'dart:async';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:trucklinkai_orignal/Core/Theme/brokerThemeCubit.dart';
import 'package:trucklinkai_orignal/Core/Widgets/hciComponents.dart';
import 'package:trucklinkai_orignal/Features/Broker%20Module/Pages/brokerChatInboxPage.dart';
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
  StreamSubscription<QuerySnapshot<Map<String, dynamic>>>? _chatsSub;
  Set<String> _pendingDriverRequestIds = {};
  int _unreadChatsCount = 0;

  final List<Widget> _pages = const [
    BrokerHomePage(),
    BrokerOrderPage(),
    BrokerDriversNetworkPage(),
    BrokerChatInboxPage(),
    BrokerProfilePage(),
  ];

  @override
  void initState() {
    super.initState();
    final uid = FirebaseAuth.instance.currentUser?.uid;
    if (uid != null && uid.isNotEmpty) {
      _subscribePendingDriverRequests(uid);
      _subscribeUnreadChats(uid);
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

  void _subscribeUnreadChats(String brokerId) {
    _chatsSub?.cancel();
    _chatsSub = FirebaseFirestore.instance
        .collection('chats')
        .where('participants', arrayContains: brokerId)
        .limit(30)
        .snapshots()
        .listen((snap) {
      if (!mounted) return;
      int total = 0;
      for (final doc in snap.docs) {
        final raw = doc.data()['unreadCount_$brokerId'];
        if (raw is num) total += raw.toInt();
      }
      if (total != _unreadChatsCount) {
        setState(() => _unreadChatsCount = total);
      }
    }, onError: (_) {});
  }

  @override
  void dispose() {
    _driverRequestsSub?.cancel();
    _chatsSub?.cancel();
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
                  icon: Icons.dashboard_outlined,
                  activeIcon: Icons.dashboard_rounded,
                  label: 'Home',
                ),
                const HciNavItem(
                  icon: Icons.receipt_long_outlined,
                  activeIcon: Icons.receipt_long_rounded,
                  label: 'Orders',
                ),
                HciNavItem(
                  icon: Icons.local_shipping_outlined,
                  activeIcon: Icons.local_shipping_rounded,
                  label: 'Fleet',
                  badgeCount: driversBadgeCount,
                ),
                HciNavItem(
                  icon: Icons.chat_bubble_outline_rounded,
                  activeIcon: Icons.chat_bubble_rounded,
                  label: 'Chat',
                  badgeCount: _unreadChatsCount,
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
