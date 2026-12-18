import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:trucklinkai_orignal/Core/Constants/app_text_styles.dart';
import 'package:trucklinkai_orignal/Core/Theme/brokerThemeCubit.dart';
import 'package:trucklinkai_orignal/Core/Theme/hciTokens.dart';
import 'package:trucklinkai_orignal/Core/Widgets/hciComponents.dart';
import 'package:trucklinkai_orignal/Core/Widgets/myReviewsPage.dart';
import 'package:trucklinkai_orignal/Features/Auth/AuthBloc/authCubit.dart';
import 'package:trucklinkai_orignal/Features/Auth/Pages/roleSelectionPage.dart';
import 'package:trucklinkai_orignal/Features/Broker%20Module/Pages/brokerPersonalInfoPage.dart';
import 'package:trucklinkai_orignal/Features/Broker%20Module/Pages/brokerSettingsPage.dart';
import 'package:trucklinkai_orignal/Features/Broker%20Module/Pages/brokerSupportPage.dart';
import 'package:trucklinkai_orignal/Features/Broker%20Module/bloc/brokerBloc/brokerCubit.dart';
import 'package:trucklinkai_orignal/Features/Broker%20Module/bloc/brokerBloc/brokerStates.dart';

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
    final p = HciModulePalette.of(context);
    return ListTile(
      onTap: onTap,
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 2),
      leading: Container(
        padding: const EdgeInsets.all(8),
        decoration: BoxDecoration(
          color: isDestructive
              ? HciBrand.coral.withValues(alpha: 0.14)
              : p.accentSoft,
          borderRadius: BorderRadius.circular(10),
        ),
        child: Icon(
          icon,
          color: isDestructive ? HciBrand.coral : p.accent,
          size: 19,
        ),
      ),
      title: Text(
        title,
        style: AppTextStyles.display(
          size: 14,
          weight: FontWeight.w700,
          color: isDestructive ? HciBrand.coral : p.textPrimary,
        ),
      ),
      subtitle: subtitle != null
          ? Text(
              subtitle,
              style: AppTextStyles.body(size: 12, color: p.textSecondary),
            )
          : null,
      trailing: isDestructive
          ? null
          : Icon(Icons.chevron_right_rounded, color: p.textMuted, size: 20),
    );
  }

  Widget buildSection(BuildContext context, List<Widget> children) {
    return HciCard(
      padding: const EdgeInsets.symmetric(vertical: 4),
      radius: 16,
      child: Column(children: children),
    );
  }

  @override
  Widget build(BuildContext context) {
    final p = HciModulePalette.of(context);

    return Scaffold(
      appBar: const HciAppBar(title: "Account", showBack: false),
      body: HciModuleCanvas(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
          child: Column(
            children: [
              // Profile Header
              HciCard(
                padding: const EdgeInsets.all(16),
                child: Row(
                  children: [
                    Container(
                      width: 52,
                      height: 52,
                      decoration: BoxDecoration(
                        gradient: p.headerGradient,
                        borderRadius: BorderRadius.circular(15),
                      ),
                      child: const Icon(
                        Icons.business_center_rounded,
                        size: 26,
                        color: Colors.white,
                      ),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          BlocBuilder<BrokerCubit, BrokerState>(
                            builder: (context, state) {
                              return Row(
                                children: [
                                  Flexible(
                                    child: Text(
                                      state is BrokerLoadedState
                                          ? state.userData ?? "Broker"
                                          : "Broker",
                                      overflow: TextOverflow.ellipsis,
                                      style: AppTextStyles.display(
                                        size: 17,
                                        weight: FontWeight.w800,
                                        color: p.textPrimary,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 6),
                                  Icon(Icons.verified_rounded, size: 17, color: p.accent),
                                ],
                              );
                            },
                          ),
                          const SizedBox(height: 3),
                          Text(
                            'Verified Freight Broker',
                            style: AppTextStyles.body(size: 12, color: p.textSecondary),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),

              const SizedBox(height: 16),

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
                Divider(height: 1, color: p.border),
                buildProfileOption(
                  context,
                  icon: Icons.payment,
                  title: 'Payment Methods',
                  subtitle: 'Payment methods will be available soon.',
                ),
              ]),

              const SizedBox(height: 14),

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
                Divider(height: 1, color: p.border),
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
                Divider(height: 1, color: p.border),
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

              const SizedBox(height: 14),

              // Inline Dark Mode toggle matching HTML `broker_profile`
              BlocBuilder<BrokerThemeCubit, ThemeMode>(
                builder: (context, mode) {
                  final isDark = mode == ThemeMode.dark;
                  final uid = FirebaseAuth.instance.currentUser?.uid ?? '';
                  return HciCard(
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                    child: SwitchListTile.adaptive(
                      contentPadding: EdgeInsets.zero,
                      title: Text(
                        'Dark Mode',
                        style: AppTextStyles.display(
                          size: 13.5,
                          weight: FontWeight.w700,
                          color: p.textPrimary,
                        ),
                      ),
                      subtitle: Text(
                        'Applies to Broker screens only',
                        style: AppTextStyles.body(size: 11.5, color: p.textMuted),
                      ),
                      value: isDark,
                      activeTrackColor: p.primaryAction,
                      onChanged: (v) =>
                          context.read<BrokerThemeCubit>().setDarkMode(v, uid: uid),
                    ),
                  );
                },
              ),

              const SizedBox(height: 18),

              // Logout Section
              HciDangerButton(
                label: 'Sign out',
                icon: Icons.logout_rounded,
                onPressed: () {
                  context.read<AuthCubit>().logOut(context);
                  Navigator.of(context, rootNavigator: true).pushAndRemoveUntil(
                    MaterialPageRoute(
                      builder: (context) => const RoleSelectionPage(),
                    ),
                    (_) => false,
                  );
                },
              ),

              const SizedBox(height: 28),
            ],
          ),
        ),
      ),
    );
  }
}
