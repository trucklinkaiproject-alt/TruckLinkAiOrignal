import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:trucklinkai_orignal/Core/Constants/appColors.dart';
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
import 'package:trucklinkai_orignal/Features/User%20Module/Widgets/appBar.dart';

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
      builder: (context) => ListTile(
        onTap: onTap,
        leading: Container(
          padding: const EdgeInsets.all(8),
          decoration: BoxDecoration(
            color: isDestructive ? const Color(0xFFFEE2E2) : Colors.grey.shade100,
            borderRadius: BorderRadius.circular(8),
          ),
          child: Icon(
            icon,
            color: isDestructive ? const Color(0xFFEF4444) : Theme.of(context).colorScheme.onSurface,
            size: 20,
          ),
        ),
        title: Text(
          title,
          style: TextStyle(
            fontWeight: FontWeight.bold,
            fontSize: 14,
            color: isDestructive ? const Color(0xFFEF4444) : Theme.of(context).colorScheme.onSurface,
          ),
        ),
        subtitle: subtitle != null
            ? Text(
                subtitle,
                style: TextStyle(fontSize: 12, color: Colors.grey[600]),
              )
            : null,
        trailing: isDestructive
            ? null
            : const Icon(Icons.chevron_right, color: Colors.grey, size: 20),
      ),
    );
  }

  Widget buildSection(List<Widget> children) {
    return Container(
      decoration: BoxDecoration(
        border: Border.all(color: Colors.grey.shade300),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(children: children),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.white,
      body: SafeArea(
        child: BlocBuilder<DriverCubit, DriverState>(
          builder: (context, state) {
            if (state is! DriverLoadedState) {
              return const Center(
                child: CircularProgressIndicator(color: Appcolors.tertiaryGreen),
              );
            }

            final driver = state.driver;
            final bool hasTruck = driver.isTruckDetailsComplete;

            return SingleChildScrollView(
              padding: const EdgeInsets.all(16),
              child: Column(
                children: [
                  AppBarContainer(title: "Driver Profile", backArrow: false),
                  const SizedBox(height: 16),

                  // Profile Header (Matches User / Broker Profile)
                  Center(
                    child: Column(
                      children: [
                        CircleAvatar(
                          radius: 50,
                          backgroundColor: Appcolors.tertiaryGreen.withValues(alpha: 0.12),
                          child: const Icon(
                            Icons.person,
                            size: 50,
                            color: Appcolors.tertiaryGreen,
                          ),
                        ),
                        const SizedBox(height: 16),
                        Text(
                          driver.name.isNotEmpty ? driver.name : "Driver",
                          style: TextStyle(
                            fontSize: 22,
                            fontWeight: FontWeight.bold,
                            color: Theme.of(context).colorScheme.onSurface,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                              decoration: BoxDecoration(
                                color: Appcolors.tertiaryGreen.withValues(alpha: 0.12),
                                borderRadius: BorderRadius.circular(10),
                              ),
                              child: const Text(
                                'Driver / Transporter',
                                style: TextStyle(
                                  color: Appcolors.tertiaryGreen,
                                  fontWeight: FontWeight.w700,
                                  fontSize: 12,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),

                  const SizedBox(height: 30),

                  // Section 1: unified Personal Information (Name & Phone editable;
                  // Email & Driver ID read-only — edited via DriverPersonalInfoPage).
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

                  const SizedBox(height: 24),

                  // Section 2: Vehicle / Truck Details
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
                    Divider(height: 1, color: Colors.grey.shade300),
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
                    Divider(height: 1, color: Colors.grey.shade300),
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

                  const SizedBox(height: 24),

                  // Section 3: Broker Network & Operations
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
                    Divider(height: 1, color: Colors.grey.shade300),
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
                    Divider(height: 1, color: Colors.grey.shade300),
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
                    Divider(height: 1, color: Colors.grey.shade300),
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

                  const SizedBox(height: 24),

                  // Section 4: Log Out (Destructive Section matching Broker / User)
                  buildSection([
                    buildProfileOption(
                      icon: Icons.logout,
                      title: 'Log Out',
                      isDestructive: true,
                      onTap: () async {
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
                  ]),

                  const SizedBox(height: 36),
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
    final theme = Theme.of(context);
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
                  style: TextStyle(
                    fontWeight: FontWeight.bold,
                    fontSize: 15,
                    color: theme.colorScheme.onSurface,
                  ),
                ),
              ),
              TextButton.icon(
                onPressed: onEdit,
                style: TextButton.styleFrom(foregroundColor: Appcolors.tertiaryGreen),
                icon: const Icon(Icons.edit_outlined, size: 18),
                label: const Text('Edit', style: TextStyle(fontWeight: FontWeight.w700)),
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
    final theme = Theme.of(context);
    return InkWell(
      borderRadius: BorderRadius.circular(8),
      onTap: editable ? onEdit : null,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Row(
          children: [
            Icon(icon, size: 20, color: theme.colorScheme.onSurfaceVariant),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(label, style: TextStyle(fontSize: 12, color: Colors.grey[600])),
                  const SizedBox(height: 2),
                  Text(
                    value.trim().isNotEmpty ? value : 'Not set',
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                      color: theme.colorScheme.onSurface,
                    ),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.only(left: 8, right: 8),
              child: editable
                  ? Icon(Icons.chevron_right, size: 20, color: Colors.grey[500])
                  : Tooltip(
                      message: 'Read-only',
                      child: Icon(Icons.lock_outline, size: 17, color: Colors.grey[500]),
                    ),
            ),
          ],
        ),
      ),
    );
  }
}
