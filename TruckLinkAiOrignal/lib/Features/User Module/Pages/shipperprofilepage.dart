import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:trucklinkai_orignal/Features/Auth/AuthBloc/authCubit.dart';
import 'package:trucklinkai_orignal/Features/Auth/Pages/roleSelectionPage.dart';
import 'package:trucklinkai_orignal/Features/User%20Module/Pages/savedAddressesPage.dart';
import 'package:trucklinkai_orignal/Features/User%20Module/Pages/shipperPersonalInfoPage.dart';
import 'package:trucklinkai_orignal/Features/User%20Module/Pages/shipperSettingsPage.dart';
import 'package:trucklinkai_orignal/Features/User%20Module/Pages/shipperSupportPage.dart';
import 'package:trucklinkai_orignal/Core/Constants/app_text_styles.dart';
import 'package:trucklinkai_orignal/Core/Theme/hciTokens.dart';
import 'package:trucklinkai_orignal/Core/Theme/themeCubit.dart';
import 'package:trucklinkai_orignal/Core/Widgets/hciComponents.dart';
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

  Widget buildSection(BuildContext context, List<Widget> children) {
    final p = HciModulePalette.of(context);
    return Container(
      decoration: BoxDecoration(
        color: p.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: p.border),
        boxShadow: [
          BoxShadow(
            color: p.shadowColor,
            blurRadius: 12,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: Column(children: children),
    );
  }

  @override
  Widget build(BuildContext context) {
    final p = HciModulePalette.of(context);

    return Scaffold(
      appBar: const HciAppBar(title: 'Account', showBack: false),
      body: HciModuleCanvas(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
          child: HciResponsiveContainer(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                HciCard(
                  padding: const EdgeInsets.all(16),
                  child: Row(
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
                            onTap: () => Navigator.push(
                              context,
                              MaterialPageRoute(
                                builder: (_) => const ShipperPersonalInfoPage(),
                              ),
                            ),
                            child: Stack(
                              children: [
                                CircleAvatar(
                                  radius: 28,
                                  backgroundColor: HciBrand.navy,
                                  backgroundImage: avatarUrl.isNotEmpty
                                      ? NetworkImage(avatarUrl)
                                      : null,
                                  child: avatarUrl.isEmpty
                                      ? const Icon(
                                          Icons.person_outline_rounded,
                                          size: 28,
                                          color: Colors.white,
                                        )
                                      : null,
                                ),
                                Positioned(
                                  right: -2,
                                  bottom: -2,
                                  child: Container(
                                    padding: const EdgeInsets.all(4),
                                    decoration: BoxDecoration(
                                      color: p.primaryAction,
                                      shape: BoxShape.circle,
                                      border: Border.all(
                                        color: p.surface,
                                        width: 2,
                                      ),
                                    ),
                                    child: const Icon(
                                      Icons.edit,
                                      size: 11,
                                      color: Colors.white,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          );
                        },
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            BlocBuilder<UserCubit, UserState>(
                              builder: (context, state) {
                                final name =
                                    context.read<UserCubit>().nameFor(state);
                                return Text(
                                  name.isNotEmpty ? name : 'Shipper',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: AppTextStyles.display(
                                    size: 17,
                                    weight: FontWeight.w800,
                                    color: p.textPrimary,
                                  ),
                                );
                              },
                            ),
                            const SizedBox(height: 2),
                            Text(
                              'Shipper Account',
                              style: AppTextStyles.body(
                                size: 12,
                                color: p.textMuted,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const HciStatusBadge(
                        label: 'Shipper',
                        tone: HciBadgeTone.info,
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 16),

                buildSection(context, [
                  buildProfileOption(
                    icon: Icons.person_outline,
                    title: 'Personal Information',
                    onTap: () => Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) => const ShipperPersonalInfoPage(),
                      ),
                    ),
                  ),
                  Divider(height: 1, color: p.border),
                  buildProfileOption(
                    icon: Icons.payment,
                    title: 'Payment Methods',
                    subtitle: 'Payment methods will be available soon.',
                    showChevron: false,
                    onTap: () {
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(
                          content: Text(
                            'Payment methods will be available soon.',
                          ),
                          duration: Duration(seconds: 2),
                        ),
                      );
                    },
                  ),
                  Divider(height: 1, color: p.border),
                  buildProfileOption(
                    icon: Icons.location_on_outlined,
                    title: 'Saved Addresses',
                    onTap: () => Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) => const SavedAddressesPage(),
                      ),
                    ),
                  ),
                ]),
                const SizedBox(height: 14),

                buildSection(context, [
                  buildProfileOption(
                    icon: Icons.help_outline,
                    title: 'Help & Support',
                    subtitle: 'FAQs & dispatch support desk',
                    onTap: () => Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) => const ShipperSupportPage(),
                      ),
                    ),
                  ),
                  Divider(height: 1, color: p.border),
                  buildProfileOption(
                    icon: Icons.settings_outlined,
                    title: 'Preferences & Settings',
                    subtitle: 'Appearance & theme controls',
                    onTap: () => Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) => const ShipperSettingsPage(),
                      ),
                    ),
                  ),
                ]),
                const SizedBox(height: 14),

                // Inline quick Dark Mode toggle matching HTML `shipper_profile`
                BlocBuilder<ThemeCubit, ThemeMode>(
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
                          'Applies to Shipper screens only',
                          style: AppTextStyles.body(size: 11.5, color: p.textMuted),
                        ),
                        value: isDark,
                        activeTrackColor: p.primaryAction,
                        onChanged: (v) => context.read<ThemeCubit>().setDarkMode(v, uid: uid),
                      ),
                    );
                  },
                ),
                const SizedBox(height: 18),

                HciDangerButton(
                  label: 'Sign out',
                  icon: Icons.logout_rounded,
                  onPressed: () {
                    context.read<AuthCubit>().logOut(context);
                    Navigator.of(context, rootNavigator: true)
                        .pushAndRemoveUntil(
                      MaterialPageRoute(
                        builder: (_) => const RoleSelectionPage(),
                      ),
                      (_) => false,
                    );
                  },
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
