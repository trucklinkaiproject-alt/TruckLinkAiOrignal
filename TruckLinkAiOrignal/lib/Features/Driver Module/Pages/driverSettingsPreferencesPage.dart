import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:trucklinkai_orignal/Core/Constants/app_text_styles.dart';
import 'package:trucklinkai_orignal/Core/Theme/driverThemeCubit.dart';
import 'package:trucklinkai_orignal/Core/Theme/hciTokens.dart';
import 'package:trucklinkai_orignal/Core/Widgets/hciComponents.dart';

class DriverSettingsPreferencesPage extends StatelessWidget {
  const DriverSettingsPreferencesPage({super.key});

  @override
  Widget build(BuildContext context) {
    final p = HciModulePalette.of(context);
    final String? uid = FirebaseAuth.instance.currentUser?.uid;
    final bool isDark = context.watch<DriverThemeCubit>().isDarkMode;

    return Builder(
      builder: (themedContext) {
        return Scaffold(
          appBar: const HciAppBar(title: 'Driver Settings'),
          body: HciModuleCanvas(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 28),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    "APPEARANCE",
                    style: AppTextStyles.body(
                      size: 11,
                      weight: FontWeight.w700,
                      color: p.textMuted,
                    ).copyWith(letterSpacing: 0.7),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    "Choose Light or Dark Theme for the Driver Module. This setting applies only to your Driver account on this device.",
                    style: AppTextStyles.body(size: 12.5, color: p.textSecondary),
                  ),
                  const SizedBox(height: 14),
                  HciCard(
                    padding: const EdgeInsets.symmetric(vertical: 4),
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
                              color: p.accentSoft,
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: Icon(
                              Icons.light_mode_rounded,
                              color: p.accent,
                              size: 20,
                            ),
                          ),
                          title: Text(
                            "Light Theme",
                            style: AppTextStyles.display(
                              size: 14.5,
                              weight: FontWeight.w700,
                              color: p.textPrimary,
                            ),
                          ),
                          subtitle: Text(
                            "Clean bright surface for daytime driving",
                            style: AppTextStyles.body(size: 12, color: p.textSecondary),
                          ),
                          trailing: Icon(
                            !isDark
                                ? Icons.radio_button_checked_rounded
                                : Icons.radio_button_off_rounded,
                            color: !isDark ? p.accent : p.textMuted,
                          ),
                        ),
                        Divider(height: 1, color: p.border),
                        ListTile(
                          onTap: () {
                            themedContext
                                .read<DriverThemeCubit>()
                                .setDarkMode(true, uid: uid);
                          },
                          leading: Container(
                            padding: const EdgeInsets.all(8),
                            decoration: BoxDecoration(
                              color: p.accentSoft,
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: Icon(
                              Icons.dark_mode_rounded,
                              color: p.accent,
                              size: 20,
                            ),
                          ),
                          title: Text(
                            "Dark Theme",
                            style: AppTextStyles.display(
                              size: 14.5,
                              weight: FontWeight.w700,
                              color: p.textPrimary,
                            ),
                          ),
                          subtitle: Text(
                            "Low-glare dark interface for night trips",
                            style: AppTextStyles.body(size: 12, color: p.textSecondary),
                          ),
                          trailing: Icon(
                            isDark
                                ? Icons.radio_button_checked_rounded
                                : Icons.radio_button_off_rounded,
                            color: isDark ? p.accent : p.textMuted,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}
