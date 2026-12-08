import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:trucklinkai_orignal/Core/Constants/appColors.dart';
import 'package:trucklinkai_orignal/Core/Widgets/myReviewsPage.dart';
import 'package:trucklinkai_orignal/Features/Auth/AuthBloc/authCubit.dart';
import 'package:trucklinkai_orignal/Features/Auth/Pages/roleSelectionPage.dart';
import 'package:trucklinkai_orignal/Features/Broker%20Module/Pages/brokerPersonalInfoPage.dart';
import 'package:trucklinkai_orignal/Features/Broker%20Module/Pages/brokerSettingsPage.dart';
import 'package:trucklinkai_orignal/Features/Broker%20Module/Pages/brokerSupportPage.dart';
import 'package:trucklinkai_orignal/Features/Broker%20Module/bloc/brokerBloc/brokerCubit.dart';
import 'package:trucklinkai_orignal/Features/Broker%20Module/bloc/brokerBloc/brokerStates.dart';
import 'package:trucklinkai_orignal/Features/User%20Module/Widgets/appBar.dart';

class BrokerProfilePage extends StatelessWidget {
  const BrokerProfilePage({super.key});

  Widget buildProfileOption(
    BuildContext context, {
    required IconData icon,
    required String title,
    String? subtitle,
    bool isDestructive = false,
    VoidCallback? onTap,
  }) {
    final theme = Theme.of(context);
    final onSurface = theme.colorScheme.onSurface;
    final muted = theme.colorScheme.onSurfaceVariant;
    final isDark = theme.brightness == Brightness.dark;

    return ListTile(
      onTap: onTap,
      leading: Container(
        padding: const EdgeInsets.all(8),
        decoration: BoxDecoration(
          color: isDestructive
              ? const Color(0xFFFEE2E2).withValues(alpha: isDark ? 0.16 : 1.0)
              : (isDark ? Colors.white.withValues(alpha: 0.08) : Colors.grey.shade100),
          borderRadius: BorderRadius.circular(8),
        ),
        child: Icon(
          icon,
          color: isDestructive ? const Color(0xFFEF4444) : onSurface,
          size: 20,
        ),
      ),
      title: Text(
        title,
        style: TextStyle(
          fontWeight: FontWeight.bold,
          fontSize: 14,
          color: isDestructive ? const Color(0xFFEF4444) : onSurface,
        ),
      ),
      subtitle: subtitle != null
          ? Text(
              subtitle,
              style: TextStyle(fontSize: 12, color: muted),
            )
          : null,
      trailing: isDestructive
          ? null
          : Icon(Icons.chevron_right, color: muted, size: 20),
    );
  }

  Widget buildSection(BuildContext context, List<Widget> children) {
    final theme = Theme.of(context);
    return Container(
      decoration: BoxDecoration(
        color: theme.cardColor,
        border: Border.all(color: theme.dividerColor.withValues(alpha: 0.55)),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Column(children: children),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final onSurface = theme.colorScheme.onSurface;
    final muted = theme.colorScheme.onSurfaceVariant;

    return Scaffold(
      backgroundColor: theme.scaffoldBackgroundColor,
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: Column(
            children: [
              AppBarContainer(title: "My Profile", backArrow: false),
              const SizedBox(height: 16),

              // Profile Header
              Center(
                child: Column(
                  children: [
                    CircleAvatar(
                      radius: 50,
                      backgroundColor: Appcolors.secondaryPurple.withValues(alpha: 0.12),
                      child: const Icon(
                        Icons.person,
                        size: 50,
                        color: Appcolors.secondaryPurple,
                      ),
                    ),
                    const SizedBox(height: 16),
                    BlocBuilder<BrokerCubit, BrokerState>(
                      builder: (context, state) {
                        return Text(
                          state is BrokerLoadedState
                              ? state.userData ?? "Broker"
                              : "Broker",
                          style: TextStyle(
                            fontSize: 22,
                            fontWeight: FontWeight.bold,
                            color: onSurface,
                          ),
                        );
                      },
                    ),
                    const SizedBox(height: 4),
                    Text('Broker', style: TextStyle(color: muted)),
                  ],
                ),
              ),

              const SizedBox(height: 30),

              // First Section
              buildSection(context, [
                buildProfileOption(
                  context,
                  icon: Icons.person_outline,
                  title: 'Personal Information',
                  subtitle: 'Edit Name & Phone Number',
                  onTap: () {
                    Navigator.push(
                      context,
                      MaterialPageRoute(builder: (_) => const BrokerPersonalInfoPage()),
                    );
                  },
                ),
                Divider(height: 1, color: theme.dividerColor.withValues(alpha: 0.5)),
                buildProfileOption(
                  context,
                  icon: Icons.business_center_outlined,
                  title: 'Change Your Role',
                  onTap: () {
                    context.read<AuthCubit>().logOut(context);
                    Navigator.pushReplacement(
                      context,
                      MaterialPageRoute(builder: (_) => const RoleSelectionPage()),
                    );
                  },
                ),
                Divider(height: 1, color: theme.dividerColor.withValues(alpha: 0.5)),
                buildProfileOption(
                  context,
                  icon: Icons.payment,
                  title: 'Payment Methods',
                  subtitle: 'Payment methods will be available soon.',
                ),
              ]),

              const SizedBox(height: 20),

              // Second Section
              buildSection(context, [
                buildProfileOption(
                  context,
                  icon: Icons.star_rate_rounded,
                  title: 'My Reviews',
                  subtitle: 'View your client ratings & feedback',
                  onTap: () {
                    final String currentBrokerId = FirebaseAuth.instance.currentUser?.uid ?? '';
                    Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) => MyReviewsPage(
                          userId: currentBrokerId,
                          userRole: 'Broker',
                        ),
                      ),
                    );
                  },
                ),
                Divider(height: 1, color: theme.dividerColor.withValues(alpha: 0.5)),
                buildProfileOption(
                  context,
                  icon: Icons.help_outline,
                  title: 'Help & Support',
                  onTap: () {
                    Navigator.push(
                      context,
                      MaterialPageRoute(builder: (_) => const BrokerSupportPage()),
                    );
                  },
                ),
                Divider(height: 1, color: theme.dividerColor.withValues(alpha: 0.5)),
                buildProfileOption(
                  context,
                  icon: Icons.settings_outlined,
                  title: 'Settings',
                  subtitle: 'Theme & preferences',
                  onTap: () {
                    Navigator.push(
                      context,
                      MaterialPageRoute(builder: (_) => const BrokerSettingsPage()),
                    );
                  },
                ),
              ]),

              const SizedBox(height: 20),

              // Logout Section
              buildSection(context, [
                buildProfileOption(
                  context,
                  icon: Icons.logout,
                  title: 'Log Out',
                  isDestructive: true,
                  onTap: () {
                    context.read<AuthCubit>().logOut(context);
                    Navigator.of(context, rootNavigator: true).pushAndRemoveUntil(
                      MaterialPageRoute(
                        builder: (context) => const RoleSelectionPage(),
                      ),
                      (_) => false,
                    );
                  },
                ),
              ]),

              const SizedBox(height: 48),
            ],
          ),
        ),
      ),
    );
  }
}
