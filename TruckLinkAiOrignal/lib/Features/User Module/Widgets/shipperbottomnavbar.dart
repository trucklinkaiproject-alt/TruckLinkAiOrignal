// import 'package:flutter/material.dart';
// import 'package:trucklinkai_orignal/Core/Constants/appColors.dart';
// import 'package:trucklinkai_orignal/Features/Shipper%20Module/Presentation/Pages/shipperalertpage.dart';
// import 'package:trucklinkai_orignal/Features/Shipper%20Module/Presentation/Pages/shipperhomePage.dart';
// import 'package:trucklinkai_orignal/Features/Shipper%20Module/Presentation/Pages/shipperorderpage.dart';
// import 'package:trucklinkai_orignal/Features/Shipper%20Module/Presentation/Pages/shipperprofilepage.dart';

// class ShipperBottomNavBar extends StatefulWidget {
//   const ShipperBottomNavBar({super.key});

//   @override
//   State<ShipperBottomNavBar> createState() => _ShipperBottomNavBarState();
// }

// class _ShipperBottomNavBarState extends State<ShipperBottomNavBar> {
//   int _currentIndex=  0;
//     final List<Widget> _pages = [
//       ShipperHomePage(),
//       ShipperOrderPage(),
//       Placeholder(),
//       ShipperAlertPage(),
//       ShipperProfilePage(),
//     ];
//   @override
//   Widget build(BuildContext context) {
    
//     return Scaffold(
//       body: _pages[_currentIndex],
//       bottomNavigationBar: BottomNavigationBar(
        
//   currentIndex: _currentIndex,
//   onTap: (index) {
//     setState(() {
//       _currentIndex = index;
//     });
//   },
//   items: const [
//     BottomNavigationBarItem(
//         icon: Icon(Icons.home_outlined),
//         label: "Home"),
//     BottomNavigationBarItem(
//         icon: Icon(Icons.list),
//         label: "Orders"),
//     BottomNavigationBarItem(
//         icon: Icon(Icons.add_circle, size: 50,color: Appcolors.primaryBlue,),
//         label: ""),
//     BottomNavigationBarItem(
//         icon: Icon(Icons.notifications_none_outlined),
//         label: "Alerts"),
//     BottomNavigationBarItem(
//         icon: Icon(Icons.person_outline),
//         label: "Profile"),
//   ],
//   iconSize: 30,
//   selectedItemColor: Appcolors.primaryBlue,
//   unselectedItemColor: Colors.black,
//   selectedLabelStyle:
//       TextStyle(color: Appcolors.primaryBlue, fontWeight: FontWeight.bold,fontSize: 12),
//   unselectedLabelStyle: TextStyle(color: Colors.black),
//   showUnselectedLabels: true,
//   backgroundColor: Colors.white,
//   elevation: 0,
//   type: BottomNavigationBarType.fixed,
//   enableFeedback: false,
//   splashFactory: NoSplash.splashFactory,
// ),

//     );
//   }
// }
import 'dart:async';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:trucklinkai_orignal/Core/Constants/appColors.dart';
import 'package:trucklinkai_orignal/Core/Theme/themeCubit.dart';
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

  final List<Widget> _pages = [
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
        .listen((snap) {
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
    }, onError: (_) {});
  }

  @override
  void dispose() {
    _notificationsSub?.cancel();
    super.dispose();
  }

  Widget _buildAlertsBadgedIcon(int count) {
    const icon = Icon(Icons.notifications_none_outlined);
    if (count <= 0) return icon;
    final String label = count > 99 ? '99+' : '$count';
    return Stack(
      clipBehavior: Clip.none,
      children: [
        icon,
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
    // Module-isolated ThemeScope for User/Shipper Module
    return UserThemeScope(
      child: Builder(
        builder: (themedContext) {
          final theme = Theme.of(themedContext);
          final navTheme = theme.bottomNavigationBarTheme;
          // Global rule: User/Shipper badge ONLY on the Alerts tab.
          final int unreadAlertsCount = _unreadAlertIds.length;

          return Scaffold(
            body: _pages[_currentIndex],
            bottomNavigationBar: Theme(
              data: theme.copyWith(
                splashColor: Colors.transparent,    // removes ripple color
                highlightColor: Colors.transparent, // removes tap highlight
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
                        icon: Icon(Icons.home_outlined), label: "Home"),
                    const BottomNavigationBarItem(
                        icon: Icon(Icons.list), label: "Orders"),
                    BottomNavigationBarItem(
                       icon: Container(
                        height: 40,
                        width: 40,
                        decoration: const BoxDecoration(
                          color: Appcolors.primaryBlue,
                          shape: BoxShape.circle,
                        ),
                        child: const Icon(Icons.add, size: 30, color: Colors.white),
                       ), label: "",),
                    BottomNavigationBarItem(
                        icon: _buildAlertsBadgedIcon(unreadAlertsCount), label: "Alerts"),
                    const BottomNavigationBarItem(
                        icon: Icon(Icons.person_outline), label: "Profile"),
                  ],
                  iconSize: 25,
                  selectedItemColor: Appcolors.primaryBlue,
                  unselectedItemColor: navTheme.unselectedItemColor ?? theme.colorScheme.onSurfaceVariant,
                  selectedLabelStyle: const TextStyle(
                      color: Appcolors.primaryBlue,
                      fontWeight: FontWeight.bold,
                      fontSize: 10),
                  unselectedLabelStyle: TextStyle(
                    color: navTheme.unselectedItemColor ?? theme.colorScheme.onSurfaceVariant,
                    fontSize: 10,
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
