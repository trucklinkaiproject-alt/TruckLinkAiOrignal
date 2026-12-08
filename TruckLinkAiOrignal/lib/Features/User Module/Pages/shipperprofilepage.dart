import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:trucklinkai_orignal/Core/Constants/appColors.dart';
import 'package:trucklinkai_orignal/Features/Auth/AuthBloc/authCubit.dart';
import 'package:trucklinkai_orignal/Features/Auth/Pages/roleSelectionPage.dart';
import 'package:trucklinkai_orignal/Features/User%20Module/Pages/savedAddressesPage.dart';
import 'package:trucklinkai_orignal/Features/User%20Module/Pages/shipperPersonalInfoPage.dart';
import 'package:trucklinkai_orignal/Features/User%20Module/Pages/shipperSettingsPage.dart';
import 'package:trucklinkai_orignal/Features/User%20Module/Pages/shipperSupportPage.dart';
import 'package:trucklinkai_orignal/Features/User%20Module/Widgets/appBar.dart';
import 'package:trucklinkai_orignal/Features/User%20Module/bloc/userBloc/usercubit.dart';
import 'package:trucklinkai_orignal/Features/User%20Module/bloc/userBloc/userstate.dart';

class ShipperProfilePage extends StatefulWidget {
  const ShipperProfilePage({super.key});

  @override
  State<ShipperProfilePage> createState() => _ShipperProfilePageState();
}

class _ShipperProfilePageState extends State<ShipperProfilePage> {
  Stream<DocumentSnapshot<Map<String, dynamic>>>? _userDocStream;

  @override
  void initState() {
    super.initState();
    final uid = FirebaseAuth.instance.currentUser?.uid ?? '';
    if (uid.isNotEmpty) {
      _userDocStream = FirebaseFirestore.instance.collection('User').doc(uid).snapshots();
    }
  }

  Widget buildProfileOption({
    required IconData icon,
    required String title,
    String? subtitle,
    bool isDestructive = false,
    bool showChevron = true,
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
              style: TextStyle(fontSize: 11.5, color: muted),
            )
          : null,
      trailing: (isDestructive || !showChevron)
          ? null
          : Icon(Icons.chevron_right, color: muted, size: 20),
    );
  }

  Widget buildSection(List<Widget> children) {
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
                    StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
                      stream: _userDocStream ?? const Stream.empty(),
                      builder: (context, snap) {
                        final uData = snap.data?.data();
                        final String avatarUrl = (uData?['profile_image_url'] ??
                                uData?['profileImage'] ??
                                uData?['photoUrl'] ??
                                '')
                            .toString()
                            .trim();

                        return GestureDetector(
                          onTap: () {
                            Navigator.push(
                              context,
                              MaterialPageRoute(builder: (_) => const ShipperPersonalInfoPage()),
                            );
                          },
                          child: Stack(
                            children: [
                              CircleAvatar(
                                radius: 50,
                                backgroundColor: Appcolors.primaryBlue.withValues(alpha: 0.12),
                                backgroundImage: avatarUrl.isNotEmpty ? NetworkImage(avatarUrl) : null,
                                child: avatarUrl.isEmpty
                                    ? const Icon(
                                        Icons.person,
                                        size: 50,
                                        color: Appcolors.primaryBlue,
                                      )
                                    : null,
                              ),
                              Positioned(
                                right: 0,
                                bottom: 0,
                                child: Container(
                                  padding: const EdgeInsets.all(6),
                                  decoration: BoxDecoration(
                                    color: Appcolors.primaryBlue,
                                    shape: BoxShape.circle,
                                    border: Border.all(color: theme.scaffoldBackgroundColor, width: 2),
                                  ),
                                  child: const Icon(Icons.edit, size: 14, color: Colors.white),
                                ),
                              ),
                            ],
                          ),
                        );
                      },
                    ),
                    const SizedBox(height: 16),

                    BlocBuilder<UserCubit, UserState>(
                      builder: (context, state) {
                        return Text(
                          state is UserLoadedState ? state.userName : "Shipper",
                          style: TextStyle(
                            fontSize: 22,
                            fontWeight: FontWeight.bold,
                            color: onSurface,
                          ),
                        );
                      },
                    ),

                    const SizedBox(height: 4),
                    Text('User', style: TextStyle(color: muted)),
                  ],
                ),
              ),

              const SizedBox(height: 30),

              // First Section
              buildSection([
                buildProfileOption(
                  icon: Icons.person_outline,
                  title: 'Personal Information',
                  onTap: () {
                    Navigator.push(
                      context,
                      MaterialPageRoute(builder: (_) => const ShipperPersonalInfoPage()),
                    );
                  },
                ),
                Divider(height: 1, color: theme.dividerColor.withValues(alpha: 0.5)),
                buildProfileOption(
                  icon: Icons.business_center_outlined,
                  title: 'Change Your Role',
                  onTap: () {
                    context.read<AuthCubit>().logOut(context);
                    Navigator.pushReplacement(
                      context,
                      MaterialPageRoute(builder: (_) => RoleSelectionPage()),
                    );
                  },
                ),
                Divider(height: 1, color: theme.dividerColor.withValues(alpha: 0.5)),
                buildProfileOption(
                  icon: Icons.payment,
                  title: 'Payment Methods',
                  subtitle: 'Payment methods will be available soon.',
                  showChevron: false,
                  onTap: () {
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(
                        content: Text('Payment methods will be available soon.'),
                        duration: Duration(seconds: 2),
                      ),
                    );
                  },
                ),
                Divider(height: 1, color: theme.dividerColor.withValues(alpha: 0.5)),
                buildProfileOption(
                  icon: Icons.location_on_outlined,
                  title: 'Saved Addresses',
                  onTap: () {
                    Navigator.push(
                      context,
                      MaterialPageRoute(builder: (_) => const SavedAddressesPage()),
                    );
                  },
                ),
              ]),

              const SizedBox(height: 20),

              // Second Section
              buildSection([
                buildProfileOption(
                  icon: Icons.help_outline,
                  title: 'Help & Support',
                  onTap: () {
                    Navigator.push(
                      context,
                      MaterialPageRoute(builder: (_) => const ShipperSupportPage()),
                    );
                  },
                ),
                Divider(height: 1, color: theme.dividerColor.withValues(alpha: 0.5)),
                buildProfileOption(
                  icon: Icons.settings_outlined,
                  title: 'Settings',
                  onTap: () {
                    Navigator.push(
                      context,
                      MaterialPageRoute(builder: (_) => const ShipperSettingsPage()),
                    );
                  },
                ),
              ]),

              const SizedBox(height: 20),

              // Logout Section
              buildSection([
                buildProfileOption(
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
