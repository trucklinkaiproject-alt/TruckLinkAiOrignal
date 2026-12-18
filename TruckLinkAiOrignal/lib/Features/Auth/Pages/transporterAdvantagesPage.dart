import 'package:flutter/material.dart';
import 'package:trucklinkai_orignal/Features/Auth/Pages/logInPage.dart';
import 'package:trucklinkai_orignal/Features/Auth/Pages/signUpPage.dart';
import 'package:trucklinkai_orignal/Features/Auth/Widgets/featureCard.dart';

class TransporterAdvantagesPage extends StatelessWidget {
  const TransporterAdvantagesPage({super.key});

  @override
  Widget build(BuildContext context) {
    return HciRoleAdvantagesView(
      workspaceLabel: 'Driver Workspace',
      headline: 'Receive trip offers, share GPS, and track earnings cleanly.',
      advantages: const [
        HciAdvantageItem(
          icon: Icons.route_outlined,
          title: 'Direct trip offers',
          description:
              'Inspect route distance, cargo load, and exact payout before accepting.',
        ),
        HciAdvantageItem(
          icon: Icons.my_location_outlined,
          title: 'Reliable online GPS',
          description:
              'Keep your availability active across tabs with automatic location heartbeats.',
        ),
        HciAdvantageItem(
          icon: Icons.bar_chart_rounded,
          title: 'Clear earnings tracking',
          description:
              'View verified completed trips, weekly payouts, and delivery performance.',
        ),
      ],
      onCreateAccount: () => Navigator.push(
        context,
        MaterialPageRoute(builder: (_) => const SignUpPage()),
      ),
      onSignIn: () => Navigator.push(
        context,
        MaterialPageRoute(builder: (_) => const LogInPage()),
      ),
    );
  }
}
