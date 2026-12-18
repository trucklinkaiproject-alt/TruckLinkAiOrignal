import 'package:flutter/material.dart';
import 'package:trucklinkai_orignal/Features/Auth/Pages/logInPage.dart';
import 'package:trucklinkai_orignal/Features/Auth/Pages/signUpPage.dart';
import 'package:trucklinkai_orignal/Features/Auth/Widgets/featureCard.dart';

class BrokerAdvantagesPage extends StatelessWidget {
  const BrokerAdvantagesPage({super.key});

  @override
  Widget build(BuildContext context) {
    return HciRoleAdvantagesView(
      workspaceLabel: 'Broker Workspace',
      headline: 'Quote, assign fleet drivers, and monitor dispatch live.',
      advantages: const [
        HciAdvantageItem(
          icon: Icons.notifications_active_outlined,
          title: 'Instant incoming requests',
          description:
              'Receive verified shipper requests matched by route distance and vehicle type.',
        ),
        HciAdvantageItem(
          icon: Icons.groups_outlined,
          title: 'Live driver network',
          description:
              'Monitor online availability, GPS heartbeats, and active rides in one view.',
        ),
        HciAdvantageItem(
          icon: Icons.description_outlined,
          title: 'Digital bilty & payouts',
          description:
              'Send transparent quotes, assign eligible drivers, and maintain completed records.',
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
