import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:trucklinkai_orignal/Core/Constants/appColors.dart';
import 'package:trucklinkai_orignal/Core/Theme/driverThemeCubit.dart';
import 'package:trucklinkai_orignal/Core/Widgets/backArrowButton.dart';

class DriverSettingsPreferencesPage extends StatelessWidget {
  const DriverSettingsPreferencesPage({super.key});

  @override
  Widget build(BuildContext context) {
    final String? uid = FirebaseAuth.instance.currentUser?.uid;

    return DriverThemeScope(
      child: Builder(
        builder: (themedContext) {
          final theme = Theme.of(themedContext);
          final bool isDark =
              themedContext.watch<DriverThemeCubit>().isDarkMode;

          return Scaffold(
            backgroundColor: theme.scaffoldBackgroundColor,
            body: SafeArea(
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final width = constraints.maxWidth;
                  final bool isMobile = width < 600;
                  final double horizontalPadding = isMobile ? 20 : width * 0.14;

                  return SingleChildScrollView(
                    padding: EdgeInsets.fromLTRB(
                      horizontalPadding,
                      16,
                      horizontalPadding,
                      28,
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            BackArrowButton(
                              onTap: () => Navigator.pop(themedContext),
                            ),
                            const Spacer(),
                            Text(
                              "Driver Settings",
                              style: TextStyle(
                                fontSize: 18,
                                fontWeight: FontWeight.w800,
                                color: theme.colorScheme.onSurface,
                              ),
                            ),
                            const Spacer(),
                            const SizedBox(width: 42),
                          ],
                        ),
                        const SizedBox(height: 26),
                        Text(
                          "Appearance",
                          style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w800,
                            color: theme.colorScheme.onSurface,
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          "Choose Light or Dark Theme for the Driver Module. This setting applies only to your Driver account on this device.",
                          style: TextStyle(
                            fontSize: 12.5,
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                        const SizedBox(height: 16),
                        Container(
                          decoration: BoxDecoration(
                            color: theme.cardColor,
                            borderRadius: BorderRadius.circular(18),
                            boxShadow: [
                              BoxShadow(
                                color: Colors.black.withValues(alpha: 0.05),
                                blurRadius: 10,
                                offset: const Offset(0, 3),
                              ),
                            ],
                          ),
                          child: Column(
                            children: [
                              ListTile(
                                onTap: () {
                                  themedContext
                                      .read<DriverThemeCubit>()
                                      .setDarkMode(false, uid: uid);
                                },
                                leading: Container(
                                  padding: const EdgeInsets.all(8),
                                  decoration: BoxDecoration(
                                    color: Appcolors.tertiaryGreen
                                        .withValues(alpha: 0.12),
                                    borderRadius: BorderRadius.circular(10),
                                  ),
                                  child: const Icon(
                                    Icons.light_mode_rounded,
                                    color: Appcolors.tertiaryGreen,
                                    size: 20,
                                  ),
                                ),
                                title: Text(
                                  "Light Theme",
                                  style: TextStyle(
                                    fontWeight: FontWeight.w700,
                                    fontSize: 14.5,
                                    color: theme.colorScheme.onSurface,
                                  ),
                                ),
                                subtitle: Text(
                                  "Clean bright surface for daytime driving",
                                  style: TextStyle(
                                    fontSize: 12,
                                    color: theme.colorScheme.onSurfaceVariant,
                                  ),
                                ),
                                trailing: Icon(
                                  !isDark
                                      ? Icons.radio_button_checked_rounded
                                      : Icons.radio_button_off_rounded,
                                  color: !isDark
                                      ? Appcolors.tertiaryGreen
                                      : theme.colorScheme.onSurfaceVariant,
                                ),
                              ),
                              Divider(height: 1, color: theme.dividerColor),
                              ListTile(
                                onTap: () {
                                  themedContext
                                      .read<DriverThemeCubit>()
                                      .setDarkMode(true, uid: uid);
                                },
                                leading: Container(
                                  padding: const EdgeInsets.all(8),
                                  decoration: BoxDecoration(
                                    color: Appcolors.tertiaryGreen
                                        .withValues(alpha: 0.12),
                                    borderRadius: BorderRadius.circular(10),
                                  ),
                                  child: const Icon(
                                    Icons.dark_mode_rounded,
                                    color: Appcolors.tertiaryGreen,
                                    size: 20,
                                  ),
                                ),
                                title: Text(
                                  "Dark Theme",
                                  style: TextStyle(
                                    fontWeight: FontWeight.w700,
                                    fontSize: 14.5,
                                    color: theme.colorScheme.onSurface,
                                  ),
                                ),
                                subtitle: Text(
                                  "Low-glare dark interface for night trips",
                                  style: TextStyle(
                                    fontSize: 12,
                                    color: theme.colorScheme.onSurfaceVariant,
                                  ),
                                ),
                                trailing: Icon(
                                  isDark
                                      ? Icons.radio_button_checked_rounded
                                      : Icons.radio_button_off_rounded,
                                  color: isDark
                                      ? Appcolors.tertiaryGreen
                                      : theme.colorScheme.onSurfaceVariant,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  );
                },
              ),
            ),
          );
        },
      ),
    );
  }
}
