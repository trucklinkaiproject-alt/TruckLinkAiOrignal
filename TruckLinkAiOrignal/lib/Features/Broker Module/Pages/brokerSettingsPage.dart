import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:trucklinkai_orignal/Core/Constants/app_text_styles.dart';
import 'package:trucklinkai_orignal/Core/Theme/brokerThemeCubit.dart';
import 'package:trucklinkai_orignal/Core/Theme/hciTokens.dart';
import 'package:trucklinkai_orignal/Core/Widgets/hciComponents.dart';

class BrokerSettingsPage extends StatelessWidget {
  const BrokerSettingsPage({super.key});

  @override
  Widget build(BuildContext context) {
    final p = HciModulePalette.of(context);
    final String uid = FirebaseAuth.instance.currentUser?.uid ?? '';

    return Scaffold(
      appBar: const HciAppBar(title: 'Broker Settings'),
      body: HciModuleCanvas(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 28),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'APPEARANCE',
                style: AppTextStyles.body(
                  size: 11,
                  weight: FontWeight.w700,
                  color: p.textMuted,
                ).copyWith(letterSpacing: 0.7),
              ),
              const SizedBox(height: 10),
              BlocBuilder<BrokerThemeCubit, ThemeMode>(
                builder: (context, themeMode) {
                  final bool isDark = themeMode == ThemeMode.dark;
                  return HciCard(
                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
                    child: SwitchListTile.adaptive(
                      secondary: Container(
                        padding: const EdgeInsets.all(9),
                        decoration: BoxDecoration(
                          color: p.accentSoft,
                          borderRadius: BorderRadius.circular(11),
                        ),
                        child: Icon(
                          isDark ? Icons.dark_mode_rounded : Icons.light_mode_rounded,
                          color: p.accent,
                        ),
                      ),
                      title: Text(
                        'Dark Mode',
                        style: AppTextStyles.display(
                          size: 14.5,
                          weight: FontWeight.w700,
                          color: p.textPrimary,
                        ),
                      ),
                      subtitle: Text(
                        isDark
                            ? 'Dark theme enabled across Broker interface'
                            : 'Light theme enabled across Broker interface',
                        style: AppTextStyles.body(size: 12, color: p.textSecondary),
                      ),
                      value: isDark,
                      onChanged: (val) {
                        context.read<BrokerThemeCubit>().setDarkMode(val, uid: uid);
                      },
                    ),
                  );
                },
              ),
            ],
          ),
        ),
      ),
    );
  }
}

