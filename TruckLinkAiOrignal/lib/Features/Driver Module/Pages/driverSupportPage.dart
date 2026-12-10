import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:trucklinkai_orignal/Core/Constants/appColors.dart';
import 'package:trucklinkai_orignal/Core/Widgets/backArrowButton.dart';
import 'package:url_launcher/url_launcher.dart';

class DriverSupportPage extends StatelessWidget {
  const DriverSupportPage({super.key});

  static const String supportEmail = 'trucklinkaiproject@gmail.com';
  static const String supportSubject = 'TruckLink AI – Driver Support';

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
    final theme = Theme.of(context);
    final onSurface = theme.colorScheme.onSurface;
    final muted = theme.colorScheme.onSurfaceVariant;

    return Scaffold(
      backgroundColor: theme.scaffoldBackgroundColor,
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, constraints) {
            final width = constraints.maxWidth;
            final bool isMobile = width < 600;
            final double horizontalPadding = isMobile ? 20 : width * 0.14;

            return SingleChildScrollView(
              padding: EdgeInsets.fromLTRB(horizontalPadding, 15, horizontalPadding, 28),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      BackArrowButton(onTap: () => Navigator.pop(context)),
                      const SizedBox(width: 14),
                      Text(
                        'Driver Help & Support',
                        style: TextStyle(
                          fontSize: 20,
                          fontWeight: FontWeight.w800,
                          color: onSurface,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 26),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(22),
                    decoration: BoxDecoration(
                      color: theme.cardColor,
                      borderRadius: BorderRadius.circular(20),
                      border: Border.all(color: theme.dividerColor.withValues(alpha: 0.4)),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Container(
                          width: 54,
                          height: 54,
                          decoration: BoxDecoration(
                            color: Appcolors.tertiaryGreen.withValues(alpha: 0.12),
                            borderRadius: BorderRadius.circular(14),
                          ),
                          child: const Icon(
                            Icons.support_agent_rounded,
                            color: Appcolors.tertiaryGreen,
                            size: 28,
                          ),
                        ),
                        const SizedBox(height: 16),
                        Text(
                          'Need help with a trip or offer?',
                          style: TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.w800,
                            color: onSurface,
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          'Contact TruckLink AI Driver Support directly by email for assignment questions, GPS assistance, or account support.',
                          style: TextStyle(fontSize: 13.5, color: muted, height: 1.45),
                        ),
                        const SizedBox(height: 18),
                        Container(
                          padding: const EdgeInsets.all(14),
                          decoration: BoxDecoration(
                            color: theme.scaffoldBackgroundColor,
                            borderRadius: BorderRadius.circular(14),
                          ),
                          child: Row(
                            children: [
                              const Icon(Icons.email_outlined, color: Appcolors.tertiaryGreen, size: 20),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Text(
                                  supportEmail,
                                  style: TextStyle(
                                    fontSize: 14,
                                    fontWeight: FontWeight.w700,
                                    color: onSurface,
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
                                icon: Icon(Icons.copy_rounded, size: 18, color: muted),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 20),
                        SizedBox(
                          width: double.infinity,
                          height: 50,
                          child: ElevatedButton.icon(
                            style: ElevatedButton.styleFrom(
                              backgroundColor: Appcolors.tertiaryGreen,
                              foregroundColor: Colors.white,
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(14),
                              ),
                            ),
                            onPressed: () => _contactSupport(context),
                            icon: const Icon(Icons.mail_outline_rounded),
                            label: const Text(
                              'Contact Support',
                              style: TextStyle(fontWeight: FontWeight.w700, fontSize: 15),
                            ),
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
  }
}

