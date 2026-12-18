import 'package:flutter/material.dart';
import 'package:trucklinkai_orignal/Core/Constants/app_text_styles.dart';
import 'package:trucklinkai_orignal/Core/Theme/hciTokens.dart';
import 'package:trucklinkai_orignal/Core/Widgets/hciComponents.dart';

class FeatureCard extends StatelessWidget {
  final Color color;
  final List<String> items;

  const FeatureCard({super.key, required this.color, required this.items});

  @override
  Widget build(BuildContext context) {
    final p = HciModulePalette.of(context);
    return Column(
      children: List.generate(items.length, (i) {
        return Padding(
          padding: EdgeInsets.only(bottom: i == items.length - 1 ? 0 : 10),
          child: HciCard(
            padding: const EdgeInsets.all(14),
            child: Row(
              children: [
                Container(
                  width: 38,
                  height: 38,
                  decoration: BoxDecoration(
                    color: color.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Icon(Icons.check_rounded, color: color, size: 19),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    items[i],
                    style: AppTextStyles.display(
                      size: 13.5,
                      weight: FontWeight.w600,
                      color: p.textPrimary,
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      }),
    );
  }
}

class HciAdvantageItem {
  final IconData icon;
  final String title;
  final String description;

  const HciAdvantageItem({
    required this.icon,
    required this.title,
    required this.description,
  });
}

/// Shared Auth Role Benefits screen layout matching HTML `auth_advantages`.
class HciRoleAdvantagesView extends StatelessWidget {
  final String workspaceLabel;
  final String headline;
  final List<HciAdvantageItem> advantages;
  final VoidCallback onCreateAccount;
  final VoidCallback onSignIn;

  const HciRoleAdvantagesView({
    super.key,
    required this.workspaceLabel,
    required this.headline,
    required this.advantages,
    required this.onCreateAccount,
    required this.onSignIn,
  });

  @override
  Widget build(BuildContext context) {
    final p = HciModulePalette.of(context);
    return Scaffold(
      appBar: const HciAppBar(title: 'Why TruckLink AI'),
      body: HciModuleCanvas(
        maxContentWidth: 560,
        child: Column(
          children: [
            Expanded(
              child: SingleChildScrollView(
                padding: const EdgeInsets.symmetric(
                  horizontal: 18,
                  vertical: 20,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    HciHeroCard(
                      padding: const EdgeInsets.all(18),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            workspaceLabel.toUpperCase(),
                            style: AppTextStyles.body(
                              size: 11,
                              weight: FontWeight.w700,
                              color: const Color(0xFFBFDBFE),
                            ),
                          ),
                          const SizedBox(height: 6),
                          Text(
                            headline,
                            style: AppTextStyles.display(
                              size: 19,
                              weight: FontWeight.w700,
                              color: Colors.white,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 18),
                    ...advantages.map(
                      (item) => Padding(
                        padding: const EdgeInsets.only(bottom: 10),
                        child: HciCard(
                          padding: const EdgeInsets.all(14),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Container(
                                width: 38,
                                height: 38,
                                decoration: BoxDecoration(
                                  color: p.accentSoft,
                                  borderRadius: BorderRadius.circular(10),
                                ),
                                child: Icon(
                                  item.icon,
                                  color: p.accent,
                                  size: 19,
                                ),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      item.title,
                                      style: AppTextStyles.display(
                                        size: 13.5,
                                        weight: FontWeight.w700,
                                        color: p.textPrimary,
                                      ),
                                    ),
                                    const SizedBox(height: 3),
                                    Text(
                                      item.description,
                                      style: AppTextStyles.body(
                                        size: 12,
                                        color: p.textSecondary,
                                        height: 1.4,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            Container(
              padding: const EdgeInsets.fromLTRB(18, 12, 18, 16),
              decoration: BoxDecoration(
                color: p.surface,
                border: Border(top: BorderSide(color: p.border)),
              ),
              child: SafeArea(
                top: false,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    HciPrimaryButton(
                      label: 'Create account',
                      onPressed: onCreateAccount,
                    ),
                    const SizedBox(height: 8),
                    HciSecondaryButton(
                      label: 'Sign in instead',
                      onPressed: onSignIn,
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
