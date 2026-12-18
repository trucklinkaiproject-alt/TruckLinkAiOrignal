import 'dart:async';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:trucklinkai_orignal/Core/Theme/themeCubit.dart';
import 'package:trucklinkai_orignal/Core/Widgets/hciComponents.dart';
import 'package:trucklinkai_orignal/Features/User%20Module/Pages/brokerListPage.dart';
import 'package:trucklinkai_orignal/Features/User%20Module/Pages/shipperhomePage.dart';
import 'package:trucklinkai_orignal/Features/User%20Module/Pages/shipperorderpage.dart';
import 'package:trucklinkai_orignal/Features/User%20Module/Pages/shipperprofilepage.dart';
import 'package:trucklinkai_orignal/Features/User%20Module/Pages/userChatInboxPage.dart';

class ShipperBottomNavBar extends StatefulWidget {
  const ShipperBottomNavBar({super.key});

  @override
  State<ShipperBottomNavBar> createState() => _ShipperBottomNavBarState();
}

class _ShipperBottomNavBarState extends State<ShipperBottomNavBar> {
  int _currentIndex = 0;

  StreamSubscription<QuerySnapshot<Map<String, dynamic>>>? _chatsSub;
  int _unreadMessagesCount = 0;

  final List<Widget> _pages = const [
    ShipperHomePage(),
    ShipperOrderPage(),
    BrokerListPage(),
    UserChatInboxPage(),
    ShipperProfilePage(),
  ];

  @override
  void initState() {
    super.initState();
    final uid = FirebaseAuth.instance.currentUser?.uid;
    if (uid != null && uid.isNotEmpty) {
      _subscribeUnreadChats(uid);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          context.read<ThemeCubit>().loadTheme(uid: uid);
        }
      });
    }
  }

  void _subscribeUnreadChats(String userId) {
    _chatsSub?.cancel();
    _chatsSub = FirebaseFirestore.instance
        .collection('chats')
        .where('participants', arrayContains: userId)
        .limit(30)
        .snapshots()
        .listen(
      (snap) {
        if (!mounted) return;
        int total = 0;
        for (final doc in snap.docs) {
          final raw = doc.data()['unreadCount_$userId'];
          if (raw is num) total += raw.toInt();
        }
        if (total != _unreadMessagesCount) {
          setState(() => _unreadMessagesCount = total);
        }
      },
      onError: (_) {},
    );
  }

  @override
  void dispose() {
    _chatsSub?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // Module-isolated ThemeScope strictly for User/Shipper Module
    return UserThemeScope(
      child: Builder(
        builder: (themedContext) {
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
                  icon: Icons.groups_outlined,
                  activeIcon: Icons.groups_rounded,
                  label: 'Brokers',
                ),
                HciNavItem(
                  icon: Icons.chat_bubble_outline_rounded,
                  activeIcon: Icons.chat_bubble_rounded,
                  label: 'Messages',
                  badgeCount: _unreadMessagesCount,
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
