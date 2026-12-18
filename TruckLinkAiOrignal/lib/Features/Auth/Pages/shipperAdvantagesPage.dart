import 'package:flutter/material.dart';
import 'package:trucklinkai_orignal/Features/Auth/Pages/logInPage.dart';
import 'package:trucklinkai_orignal/Features/Auth/Pages/signUpPage.dart';
import 'package:trucklinkai_orignal/Features/Auth/Widgets/featureCard.dart';

class ShipperAdvantagesPage extends StatefulWidget {
  const ShipperAdvantagesPage({super.key});

  @override
  State<ShipperAdvantagesPage> createState() => _ShipperAdvantagesPageState();
}

class _ShipperAdvantagesPageState extends State<ShipperAdvantagesPage> {
  @override
  Widget build(BuildContext context) {
    return HciRoleAdvantagesView(
      workspaceLabel: 'Shipper Workspace',
      headline: 'Built for fast, predictable freight dispatch.',
      advantages: const [
        HciAdvantageItem(
          icon: Icons.verified_user_outlined,
          title: 'Verified partners only',
          description:
              'Every broker and driver completes email and document checks before dispatch.',
        ),
        HciAdvantageItem(
          icon: Icons.location_on_outlined,
          title: 'Live GPS availability',
          description:
              'Match requests only to online drivers with active location heartbeats within 150 km.',
        ),
        HciAdvantageItem(
          icon: Icons.description_outlined,
          title: 'Digital bilty & audit trail',
          description:
              'Generate printable consignment notes and track every status change in real time.',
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
