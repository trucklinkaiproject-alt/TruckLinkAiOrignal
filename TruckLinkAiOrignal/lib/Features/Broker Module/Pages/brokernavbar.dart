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
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          context.read<ThemeCubit>().loadTheme(uid: uid);
        }
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final navTheme = theme.bottomNavigationBarTheme;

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
            items: const [
              BottomNavigationBarItem(
                icon: Icon(Icons.home),
                label: "Dashboard",
              ),
              BottomNavigationBarItem(icon: Icon(Icons.list), label: "Orders"),
              BottomNavigationBarItem(
                icon: Icon(Icons.drive_eta_rounded),
                label: "Drivers",
              ),
              BottomNavigationBarItem(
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
