import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:trucklinkai_orignal/Core/Constants/app_text_styles.dart';
import 'package:trucklinkai_orignal/Core/Theme/hciTokens.dart';
import 'package:trucklinkai_orignal/Core/Widgets/hciComponents.dart';
import 'package:trucklinkai_orignal/Features/User%20Module/Pages/shipperSupportPage.dart';
import 'package:url_launcher/url_launcher.dart';

class BrokerSupportPage extends StatelessWidget {
  const BrokerSupportPage({super.key});

  // Reuse Shipper's exact configured support recipient
  static const String supportEmail = ShipperSupportPage.supportEmail;
  static const String supportDisplayName = 'TruckLink AI Project';
  static const String supportSubject = 'TruckLink AI – Broker Support';

  Future<void> _contactSupport(BuildContext context) async {
    final Uri emailUri = Uri(
      scheme: 'mailto',
      path: supportEmail,
      query: 'subject=${Uri.encodeComponent(supportSubject)}',
    );

    try {
      final bool launched = await launchUrl(
        emailUri,
        mode: LaunchMode.externalApplication,
      );
      if (!launched && context.mounted) {
        _showFallbackNotice(context);
      }
    } catch (_) {
      if (context.mounted) {
        _showFallbackNotice(context);
      }
    }
  }

  void _showFallbackNotice(BuildContext context) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: const Text(
          'No email app found on this device. Tap Copy Email to contact $supportEmail.',
        ),
        action: SnackBarAction(
          label: 'Copy Email',
          onPressed: () {
            Clipboard.setData(const ClipboardData(text: supportEmail));
          },
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final p = HciModulePalette.of(context);

    return Scaffold(
      appBar: const HciAppBar(title: 'Broker Help & Support'),
      body: HciModuleCanvas(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 28),
          child: HciCard(
            padding: const EdgeInsets.all(20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: 52,
                  height: 52,
                  decoration: BoxDecoration(
                    color: p.accentSoft,
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: Icon(
                    Icons.support_agent_rounded,
                    color: p.accent,
                    size: 28,
                  ),
                ),
                const SizedBox(height: 16),
                Text(
                  supportDisplayName,
                  style: AppTextStyles.display(
                    size: 18,
                    weight: FontWeight.w800,
                    color: p.textPrimary,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  'Need help managing orders, driver assignments, or account settings? Reach our support team directly.',
                  style: AppTextStyles.body(
                    size: 13.5,
                    color: p.textSecondary,
                    height: 1.45,
                  ),
                ),
                const SizedBox(height: 18),
                HciNestedCard(
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                  child: Row(
                    children: [
                      Icon(Icons.email_outlined, color: p.accent, size: 20),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          supportEmail,
                          style: AppTextStyles.display(
                            size: 13.5,
                            weight: FontWeight.w700,
                            color: p.textPrimary,
                          ),
                        ),
                      ),
                      IconButton(
                        tooltip: 'Copy email',
                        onPressed: () {
                          Clipboard.setData(const ClipboardData(text: supportEmail));
                          ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(
                              content: Text('Support email copied to clipboard.'),
                              duration: Duration(seconds: 2),
                            ),
                          );
                        },
                        icon: Icon(Icons.copy_rounded, size: 18, color: p.textSecondary),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 20),
                HciPrimaryButton(
                  label: 'Contact Support',
                  icon: Icons.mail_outline_rounded,
                  onPressed: () => _contactSupport(context),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

