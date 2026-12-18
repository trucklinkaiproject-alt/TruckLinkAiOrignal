import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:trucklinkai_orignal/Core/Constants/app_text_styles.dart';
import 'package:trucklinkai_orignal/Core/Theme/driverThemeCubit.dart';
import 'package:trucklinkai_orignal/Core/Theme/hciTokens.dart';
import 'package:trucklinkai_orignal/Core/Widgets/hciComponents.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:trucklinkai_orignal/Features/Auth/AuthBloc/authCubit.dart';
import 'package:trucklinkai_orignal/Features/Auth/Pages/roleSelectionPage.dart';
import 'package:trucklinkai_orignal/Core/Widgets/myReviewsPage.dart';
import 'package:trucklinkai_orignal/Features/Driver%20Module/Pages/driverPersonalInfoPage.dart';
import 'package:trucklinkai_orignal/Features/Driver%20Module/Pages/driverSettingsPreferencesPage.dart';
import 'package:trucklinkai_orignal/Features/Driver%20Module/Pages/driverSupportPage.dart';
import 'package:trucklinkai_orignal/Features/Driver%20Module/Pages/driverTruckDetailsPage.dart';
import 'package:trucklinkai_orignal/Features/Driver%20Module/Pages/findBrokerPage.dart';
import 'package:trucklinkai_orignal/Features/Driver%20Module/bloc/driverBloc/driverCubit.dart';
import 'package:trucklinkai_orignal/Features/Driver%20Module/bloc/driverBloc/driverState.dart';

class DriverSettingsPage extends StatelessWidget {
  const DriverSettingsPage({super.key});

  Widget buildProfileOption({
    required IconData icon,
    required String title,
    String? subtitle,
    bool isDestructive = false,
    VoidCallback? onTap,
  }) {
    return Builder(
      builder: (context) {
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
      },
    );
  }

  Widget buildSection(List<Widget> children) {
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
        child: BlocBuilder<DriverCubit, DriverState>(
          builder: (context, state) {
            if (state is! DriverLoadedState) {
              return Center(
                child: CircularProgressIndicator(color: p.accent),
              );
            }

            final driver = state.driver;
            final bool hasTruck = driver.isTruckDetailsComplete;
            final String initials = driver.name
                .trim()
                .split(RegExp(r"\s+"))
                .map((e) => e.isNotEmpty ? e[0] : "")
                .take(2)
                .join()
                .toUpperCase();

            return SingleChildScrollView(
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
                            shape: BoxShape.circle,
                          ),
                          alignment: Alignment.center,
                          child: Text(
                            initials.isNotEmpty ? initials : "D",
                            style: AppTextStyles.display(
                              size: 19,
                              weight: FontWeight.w800,
                              color: Colors.white,
                            ),
                          ),
                        ),
                        const SizedBox(width: 14),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                driver.name.isNotEmpty ? driver.name : "Driver",
                                style: AppTextStyles.display(
                                  size: 17,
                                  weight: FontWeight.w800,
                                  color: p.textPrimary,
                                ),
                              ),
                              const SizedBox(height: 3),
                              Text(
                                '${driver.vehicleType ?? "Vehicle"} · ${driver.vehicleNumber ?? "Plate N/A"} · ${driver.driverRating > 0 ? "${driver.driverRating.toStringAsFixed(1)} ★" : "New"}',
                                style: AppTextStyles.body(
                                  size: 12,
                                  color: p.textSecondary,
                                  tabular: true,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),

                  const SizedBox(height: 16),

                  buildSection([
                    _PersonalInfoCard(
                      name: driver.name,
                      email: driver.email,
                      phone: driver.phone,
                      driverId: driver.driverId,
                      onEdit: () {
                        Navigator.push(
                          context,
                          MaterialPageRoute(builder: (_) => const DriverPersonalInfoPage()),
                        );
                      },
                    ),
                  ]),

                  const SizedBox(height: 14),

                  buildSection([
                    buildProfileOption(
                      icon: Icons.local_shipping_outlined,
                      title: 'Vehicle Type',
                      subtitle: driver.vehicleType ?? 'Not specified',
                      onTap: () {
                        Navigator.push(
                          context,
                          MaterialPageRoute(
                            builder: (_) => const DriverTruckDetailsPage(),
                          ),
                        );
                      },
                    ),
                    Divider(height: 1, color: p.border),
                    buildProfileOption(
                      icon: Icons.pin_outlined,
                      title: 'Truck Number',
                      subtitle: driver.vehicleNumber ?? 'Not specified',
                      onTap: () {
                        Navigator.push(
                          context,
                          MaterialPageRoute(
                            builder: (_) => const DriverTruckDetailsPage(),
                          ),
                        );
                      },
                    ),
                    Divider(height: 1, color: p.border),
                    buildProfileOption(
                      icon: Icons.edit_note_rounded,
                      title: hasTruck ? 'Edit Truck Details' : 'Add Truck Details',
                      onTap: () {
                        Navigator.push(
                          context,
                          MaterialPageRoute(
                            builder: (_) => const DriverTruckDetailsPage(),
                          ),
                        );
                      },
                    ),
                  ]),

                  const SizedBox(height: 14),

                  buildSection([
                    buildProfileOption(
                      icon: Icons.business_outlined,
                      title: 'Broker Network',
                      subtitle: (driver.brokerId != null && driver.brokerId!.trim().isNotEmpty)
                          ? 'Connected to ${state.brokerName ?? driver.brokerName ?? 'Broker'} • Leave or change Broker'
                          : 'Not Connected • Tap to find & join a Broker',
                      onTap: () {
                        Navigator.push(
                          context,
                          MaterialPageRoute(
                            builder: (_) => const FindBrokerPage(),
                          ),
                        );
                      },
                    ),
                    Divider(height: 1, color: p.border),
                    buildProfileOption(
                      icon: Icons.star_rate_rounded,
                      title: 'My Reviews',
                      subtitle: driver.driverRating > 0
                          ? '${driver.driverRating.toStringAsFixed(1)} ★ Rating'
                          : 'View your ratings & feedback',
                      onTap: () {
                        Navigator.push(
                          context,
                          MaterialPageRoute(
                            builder: (_) => MyReviewsPage(
                              userId: driver.driverId,
                              userRole: 'Driver',
                              userName: driver.name,
                            ),
                          ),
                        );
                      },
                    ),
                    Divider(height: 1, color: p.border),
                    buildProfileOption(
                      icon: Icons.settings_outlined,
                      title: 'Settings',
                      subtitle: 'Appearance & Theme (Light / Dark)',
                      onTap: () {
                        Navigator.push(
                          context,
                          MaterialPageRoute(
                            builder: (_) => const DriverSettingsPreferencesPage(),
                          ),
                        );
                      },
                    ),
                    Divider(height: 1, color: p.border),
                    buildProfileOption(
                      icon: Icons.help_outline,
                      title: 'Help & Support',
                      subtitle: 'Contact TruckLink AI Driver Support',
                      onTap: () {
                        Navigator.push(
                          context,
                          MaterialPageRoute(builder: (_) => const DriverSupportPage()),
                        );
                      },
                    ),
                  ]),

                  const SizedBox(height: 14),

                  // Inline Dark Mode toggle matching HTML `driver_settings`
                  BlocBuilder<DriverThemeCubit, ThemeMode>(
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
                            'Applies to Driver screens only',
                            style: AppTextStyles.body(size: 11.5, color: p.textMuted),
                          ),
                          value: isDark,
                          activeTrackColor: p.accent,
                          onChanged: (v) =>
                              context.read<DriverThemeCubit>().setDarkMode(v, uid: uid),
                        ),
                      );
                    },
                  ),

                  const SizedBox(height: 18),

                  HciDangerButton(
                    label: 'Sign out',
                    icon: Icons.logout_rounded,
                    onPressed: () async {
                      await context.read<AuthCubit>().logOut(context);
                      if (context.mounted) {
                        Navigator.of(context, rootNavigator: true).pushAndRemoveUntil(
                          MaterialPageRoute(
                            builder: (context) => const RoleSelectionPage(),
                          ),
                          (_) => false,
                        );
                      }
                    },
                  ),

                  const SizedBox(height: 28),
                ],
              ),
            );
          },
        ),
      ),
    );
  }
}

class _PersonalInfoCard extends StatelessWidget {
  final String name;
  final String email;
  final String phone;
  final String driverId;
  final VoidCallback onEdit;

  const _PersonalInfoCard({
    required this.name,
    required this.email,
    required this.phone,
    required this.driverId,
    required this.onEdit,
  });

  @override
  Widget build(BuildContext context) {
    final p = HciModulePalette.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 8, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  'Personal Information',
                  style: AppTextStyles.display(
                    size: 14.5,
                    weight: FontWeight.w800,
                    color: p.textPrimary,
                  ),
                ),
              ),
              TextButton.icon(
                onPressed: onEdit,
                style: TextButton.styleFrom(foregroundColor: p.accent),
                icon: const Icon(Icons.edit_outlined, size: 17),
                label: Text(
                  'Edit',
                  style: AppTextStyles.display(
                    size: 13,
                    weight: FontWeight.w700,
                    color: p.accent,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          _infoRow(context, Icons.person_outline, 'Driver Name', name, editable: true),
          _infoRow(context, Icons.email_outlined, 'Email Address', email),
          _infoRow(context, Icons.phone_outlined, 'Phone Number', phone, editable: true),
          _infoRow(context, Icons.badge_outlined, 'Driver ID', driverId),
        ],
      ),
    );
  }

  Widget _infoRow(
    BuildContext context,
    IconData icon,
    String label,
    String value, {
    bool editable = false,
  }) {
    final p = HciModulePalette.of(context);
    return InkWell(
      borderRadius: BorderRadius.circular(8),
      onTap: editable ? onEdit : null,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Row(
          children: [
            Icon(icon, size: 19, color: p.textMuted),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(label, style: AppTextStyles.body(size: 11.5, color: p.textMuted)),
                  const SizedBox(height: 2),
                  Text(
                    value.trim().isNotEmpty ? value : 'Not set',
                    style: AppTextStyles.display(
                      size: 13.5,
                      weight: FontWeight.w600,
                      color: p.textPrimary,
                    ),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.only(left: 8, right: 8),
              child: editable
                  ? Icon(Icons.chevron_right_rounded, size: 20, color: p.textMuted)
                  : Tooltip(
                      message: 'Read-only',
                      child: Icon(Icons.lock_outline, size: 16, color: p.textMuted),
                    ),
            ),
          ],
        ),
      ),
    );
  }
}
