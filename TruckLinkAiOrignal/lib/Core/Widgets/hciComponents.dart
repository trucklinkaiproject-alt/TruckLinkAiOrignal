import 'package:flutter/material.dart';
import 'package:trucklinkai_orignal/Core/Constants/app_text_styles.dart';
import 'package:trucklinkai_orignal/Core/Constants/responsiveClass.dart';
import 'package:trucklinkai_orignal/Core/Theme/hciTokens.dart';

/// Atmospheric module canvas matching `.phone-shell` / `.mod-*` background gradients.
class HciModuleCanvas extends StatelessWidget {
  final Widget child;
  final double? maxContentWidth;
  final bool centerContent;

  const HciModuleCanvas({
    super.key,
    required this.child,
    this.maxContentWidth,
    this.centerContent = false,
  });

  @override
  Widget build(BuildContext context) {
    final p = HciModulePalette.of(context);
    final grad = p.canvasGradient;
    final stops = grad.length == 4
        ? const [0.0, 0.34, 0.70, 1.0]
        : const [0.0, 0.50, 1.0];

    Widget inner = child;
    if (maxContentWidth != null) {
      inner = Align(
        alignment: centerContent ? Alignment.center : Alignment.topCenter,
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: maxContentWidth!),
          child: inner,
        ),
      );
    }

    return DecoratedBox(
      decoration: BoxDecoration(
        color: p.canvasBase,
        gradient: LinearGradient(
          begin: const Alignment(-0.4, -1.0),
          end: const Alignment(0.4, 1.0),
          colors: grad,
          stops: stops,
        ),
      ),
      child: Stack(
        fit: StackFit.expand,
        children: [
          IgnorePointer(
            child: Align(
              alignment: Alignment.topRight,
              child: Container(
                width: 240,
                height: 200,
                decoration: BoxDecoration(
                  gradient: RadialGradient(
                    colors: [p.canvasGlowTop, p.canvasGlowTop.withValues(alpha: 0)],
                  ),
                ),
              ),
            ),
          ),
          IgnorePointer(
            child: Align(
              alignment: Alignment.bottomLeft,
              child: Container(
                width: 220,
                height: 200,
                decoration: BoxDecoration(
                  gradient: RadialGradient(
                    colors: [
                      p.canvasGlowBottom,
                      p.canvasGlowBottom.withValues(alpha: 0),
                    ],
                  ),
                ),
              ),
            ),
          ),
          inner,
        ],
      ),
    );
  }
}

/// Top module gradient AppBar matching `.p-header` + frosted glass back/action pills.
class HciAppBar extends StatelessWidget implements PreferredSizeWidget {
  final String title;
  final String? subtitle;
  final bool showBack;
  final VoidCallback? onBack;
  final List<Widget> actions;

  const HciAppBar({
    super.key,
    required this.title,
    this.subtitle,
    this.showBack = true,
    this.onBack,
    this.actions = const [],
  });

  @override
  Size get preferredSize => Size.fromHeight(subtitle != null ? 64 : 58);

  @override
  Widget build(BuildContext context) {
    final p = HciModulePalette.of(context);
    final canPop = showBack && (onBack != null || Navigator.of(context).canPop());
    return Container(
      decoration: BoxDecoration(
        gradient: p.headerGradient,
        border: const Border(
          bottom: BorderSide(color: Color(0x1FFFFFFF), width: 1),
        ),
        boxShadow: const [
          BoxShadow(
            color: Color(0x240D2342),
            blurRadius: 12,
            offset: Offset(0, 4),
          ),
        ],
      ),
      child: SafeArea(
        bottom: false,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          child: Row(
            children: [
              if (canPop) ...[
                InkWell(
                  onTap: onBack ?? () => Navigator.of(context).maybePop(),
                  borderRadius: BorderRadius.circular(10),
                  child: Container(
                    width: 36,
                    height: 36,
                    decoration: BoxDecoration(
                      color: const Color(0x24FFFFFF),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: const Icon(
                      Icons.arrow_back_rounded,
                      color: Colors.white,
                      size: 18,
                    ),
                  ),
                ),
                const SizedBox(width: 10),
              ],
              Expanded(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppTextStyles.display(
                        size: 16.5,
                        weight: FontWeight.w700,
                        color: Colors.white,
                      ),
                    ),
                    if (subtitle != null)
                      Text(
                        subtitle!,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppTextStyles.body(
                          size: 11.5,
                          color: Colors.white.withValues(alpha: 0.78),
                        ),
                      ),
                  ],
                ),
              ),
              if (actions.isNotEmpty) ...[
                const SizedBox(width: 8),
                Row(mainAxisSize: MainAxisSize.min, children: actions),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// Frosted translucent header pill matching `.p-header-pill`.
class HciHeaderPill extends StatelessWidget {
  final Widget child;
  final VoidCallback? onTap;

  const HciHeaderPill({super.key, required this.child, this.onTap});

  @override
  Widget build(BuildContext context) {
    return Material(
      color: const Color(0x2EFFFFFF),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(10),
        side: const BorderSide(color: Color(0x47FFFFFF)),
      ),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(10),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          child: DefaultTextStyle(
            style: AppTextStyles.display(
              size: 12,
              weight: FontWeight.w700,
              color: Colors.white,
            ),
            child: IconTheme(
              data: const IconThemeData(color: Colors.white, size: 17),
              child: child,
            ),
          ),
        ),
      ),
    );
  }
}

/// Elevated surface card matching `.p-card`.
class HciCard extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry padding;
  final Color? borderColor;
  final double borderWidth;
  final double radius;
  final VoidCallback? onTap;
  final Color? backgroundColor;

  const HciCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(14),
    this.borderColor,
    this.borderWidth = 1,
    this.radius = 16,
    this.onTap,
    this.backgroundColor,
  });

  @override
  Widget build(BuildContext context) {
    final p = HciModulePalette.of(context);
    final br = BorderRadius.circular(radius);
    return Container(
      decoration: BoxDecoration(
        color: backgroundColor ?? p.surface,
        borderRadius: br,
        border: Border.all(
          color: borderColor ?? p.border,
          width: borderWidth,
        ),
        boxShadow: [
          BoxShadow(
            color: p.shadowColor,
            blurRadius: 14,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: Material(
        color: Colors.transparent,
        borderRadius: br,
        child: onTap != null
            ? InkWell(
                onTap: onTap,
                borderRadius: br,
                child: Padding(padding: padding, child: child),
              )
            : Padding(padding: padding, child: child),
      ),
    );
  }
}

/// Nested container card matching `.p-card-alt`.
class HciNestedCard extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry padding;
  final double radius;

  const HciNestedCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
    this.radius = 13,
  });

  @override
  Widget build(BuildContext context) {
    final p = HciModulePalette.of(context);
    return Container(
      padding: padding,
      decoration: BoxDecoration(
        color: p.surfaceAlt,
        borderRadius: BorderRadius.circular(radius),
        border: Border.all(color: p.border),
      ),
      child: child,
    );
  }
}

/// Luminous AI Match card matching `.p-card-ai`.
class HciAiCard extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry padding;

  const HciAiCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(16),
  });

  @override
  Widget build(BuildContext context) {
    final p = HciModulePalette.of(context);
    return Container(
      padding: padding,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(16),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: p.aiCardGradient,
          stops: const [0.0, 0.54, 1.0],
        ),
        border: Border.all(color: p.aiCardBorder, width: 1.5),
        boxShadow: [
          BoxShadow(
            color: p.isDark
                ? const Color(0x59000000)
                : const Color(0x1F2563EB),
            blurRadius: 22,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      child: child,
    );
  }
}

/// Module Hero gradient card matching `.p-hero` with glass pill badge support.
class HciHeroCard extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry padding;
  final LinearGradient? gradientOverride;

  const HciHeroCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(18),
    this.gradientOverride,
  });

  @override
  Widget build(BuildContext context) {
    final p = HciModulePalette.of(context);
    return ClipRRect(
      borderRadius: BorderRadius.circular(20),
      child: Container(
        decoration: BoxDecoration(
          gradient: gradientOverride ?? p.heroGradient,
          borderRadius: BorderRadius.circular(20),
          boxShadow: [
            BoxShadow(
              color: p.isDark
                  ? const Color(0x6B000000)
                  : const Color(0x240D2342),
              blurRadius: 26,
              offset: const Offset(0, 10),
            ),
          ],
        ),
        child: Stack(
          children: [
            Positioned(
              right: -28,
              top: -28,
              child: IgnorePointer(
                child: Container(
                  width: 112,
                  height: 112,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    border: Border.all(
                      color: const Color(0x12FFFFFF),
                      width: 18,
                    ),
                  ),
                ),
              ),
            ),
            Padding(padding: padding, child: child),
          ],
        ),
      ),
    );
  }
}

enum HciKpiTone { blue, mint, amber, indigo }

/// Tinted KPI statistic card matching `.kpi-tile-blue/mint/amber/indigo`.
class HciKpiTile extends StatelessWidget {
  final HciKpiTone tone;
  final String label;
  final String value;
  final IconData? icon;
  final bool centered;
  final VoidCallback? onTap;

  const HciKpiTile({
    super.key,
    required this.tone,
    required this.label,
    required this.value,
    this.icon,
    this.centered = false,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final p = HciModulePalette.of(context);
    late Color lightTop;
    late Color lightMid;
    late Color lightBorder;
    late Color accent;

    switch (tone) {
      case HciKpiTone.blue:
        lightTop = const Color(0xFFE0EEFF);
        lightMid = const Color(0xFFF4F8FF);
        lightBorder = const Color(0xFFC4DAFB);
        accent = p.isDark ? const Color(0xFF60A5FA) : HciBrand.blue;
        break;
      case HciKpiTone.mint:
        lightTop = const Color(0xFFD5F5EE);
        lightMid = const Color(0xFFEEFBF8);
        lightBorder = const Color(0xFFADE6D9);
        accent = p.isDark ? const Color(0xFF5EEAD4) : HciBrand.mint;
        break;
      case HciKpiTone.amber:
        lightTop = const Color(0xFFFDECC8);
        lightMid = const Color(0xFFFFF7E8);
        lightBorder = const Color(0xFFF8D794);
        accent = p.isDark ? const Color(0xFFFCD34D) : HciBrand.amber;
        break;
      case HciKpiTone.indigo:
        lightTop = const Color(0xFFE2E6FF);
        lightMid = const Color(0xFFF2F4FF);
        lightBorder = const Color(0xFFC7CEFA);
        accent = p.isDark ? const Color(0xFFA5B4FC) : HciBrand.indigo;
        break;
    }

    final tile = Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
      decoration: BoxDecoration(
        gradient: p.kpiGradient(lightTop, lightMid),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: p.isDark ? p.border : lightBorder),
        boxShadow: [
          BoxShadow(
            color: p.isDark
                ? const Color(0x33000000)
                : accent.withValues(alpha: 0.08),
            blurRadius: 10,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: centered
          ? Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (icon != null) ...[
                  Icon(icon, size: 15, color: accent),
                  const SizedBox(height: 4),
                ],
                Text(
                  value,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppTextStyles.display(
                    size: 19,
                    weight: FontWeight.w800,
                    color: accent,
                    tabular: true,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.center,
                  style: AppTextStyles.body(
                    size: 11,
                    weight: FontWeight.w600,
                    color: p.textSecondary,
                  ),
                ),
              ],
            )
          : Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppTextStyles.body(
                          size: 11,
                          weight: FontWeight.w600,
                          color: p.textSecondary,
                        ),
                      ),
                    ),
                    if (icon != null) Icon(icon, size: 14, color: accent),
                  ],
                ),
                const SizedBox(height: 4),
                Text(
                  value,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppTextStyles.display(
                    size: 21,
                    weight: FontWeight.w800,
                    color: accent,
                    tabular: true,
                  ),
                ),
              ],
            ),
    );

    if (onTap == null) return tile;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(16),
      child: tile,
    );
  }
}

enum HciBadgeTone { ok, warn, bad, info, indigo, neutral }

/// Semantic pill badge matching `.p-badge-*` in both Light & Dark Mode.
class HciStatusBadge extends StatelessWidget {
  final String label;
  final HciBadgeTone tone;
  final bool pulseDot;
  final IconData? icon;

  const HciStatusBadge({
    super.key,
    required this.label,
    required this.tone,
    this.pulseDot = false,
    this.icon,
  });

  factory HciStatusBadge.fromStatus(String rawStatus, {String? customLabel}) {
    final s = rawStatus.trim().toLowerCase();
    final text = customLabel ?? rawStatus;
    if (s.contains('complet') ||
        s.contains('deliver') ||
        s == 'online' ||
        s == 'verified' ||
        s == 'available') {
      return HciStatusBadge(
        label: text,
        tone: HciBadgeTone.ok,
        pulseDot: s == 'online',
      );
    }
    if (s.contains('cancel') || s.contains('reject') || s.contains('block')) {
      return HciStatusBadge(label: text, tone: HciBadgeTone.bad);
    }
    if (s.contains('transit') ||
        s.contains('accept') ||
        s.contains('driver_offer_sent') ||
        s.contains('arrived') ||
        s.contains('heading')) {
      return HciStatusBadge(label: text, tone: HciBadgeTone.info);
    }
    if (s.contains('pending') ||
        s.contains('fare_offered') ||
        s.contains('quote') ||
        s.contains('ride') ||
        s.contains('incoming')) {
      return HciStatusBadge(label: text, tone: HciBadgeTone.warn);
    }
    if (s == 'ai' || s.contains('recommend')) {
      return HciStatusBadge(label: text, tone: HciBadgeTone.indigo);
    }
    return HciStatusBadge(label: text, tone: HciBadgeTone.neutral);
  }

  @override
  Widget build(BuildContext context) {
    final isDark = HciModulePalette.of(context).isDark;
    late Color bg;
    late Color fg;
    late Color br;

    switch (tone) {
      case HciBadgeTone.ok:
        bg = isDark ? const Color(0x3D0D9488) : const Color(0xFFE6F7F4);
        fg = isDark ? const Color(0xFF5EEAD4) : const Color(0xFF0F766E);
        br = isDark ? const Color(0x475EEAD4) : const Color(0xFFB7EAE0);
        break;
      case HciBadgeTone.warn:
        bg = isDark ? const Color(0x42D97706) : const Color(0xFFFFF5E1);
        fg = isDark ? const Color(0xFFFCD34D) : const Color(0xFFB45309);
        br = isDark ? const Color(0x47FCD34D) : const Color(0xFFFDE1A8);
        break;
      case HciBadgeTone.bad:
        bg = isDark ? const Color(0x42DC2626) : const Color(0xFFFFF0F0);
        fg = isDark ? const Color(0xFFFCA5A5) : const Color(0xFFB91C1C);
        br = isDark ? const Color(0x47FCA5A5) : const Color(0xFFFECACA);
        break;
      case HciBadgeTone.info:
        bg = isDark ? const Color(0x422563EB) : const Color(0xFFEAF2FF);
        fg = isDark ? const Color(0xFF93C5FD) : const Color(0xFF1D4ED8);
        br = isDark ? const Color(0x4793C5FD) : const Color(0xFFC6DCFF);
        break;
      case HciBadgeTone.indigo:
        bg = isDark ? const Color(0x474F46E5) : const Color(0xFFEEF2FF);
        fg = isDark ? const Color(0xFFA5B4FC) : const Color(0xFF4338CA);
        br = isDark ? const Color(0x47A5B4FC) : const Color(0xFFC7D2FE);
        break;
      case HciBadgeTone.neutral:
        bg = isDark ? const Color(0xFF1E293B) : const Color(0xFFF1F5F9);
        fg = isDark ? const Color(0xFFCBD5E1) : const Color(0xFF475569);
        br = isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0);
        break;
    }

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3.5),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: br),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (pulseDot) ...[
            HciPulseDot(color: fg),
            const SizedBox(width: 5),
          ] else if (icon != null) ...[
            Icon(icon, size: 11, color: fg),
            const SizedBox(width: 4),
          ],
          Text(
            label,
            style: AppTextStyles.body(
              size: 10.5,
              weight: FontWeight.w700,
              color: fg,
            ),
          ),
        ],
      ),
    );
  }
}

class HciPulseDot extends StatelessWidget {
  final Color color;
  const HciPulseDot({super.key, this.color = HciBrand.mint});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 7,
      height: 7,
      decoration: BoxDecoration(
        color: color,
        shape: BoxShape.circle,
        boxShadow: [
          BoxShadow(color: color.withValues(alpha: 0.45), blurRadius: 5),
        ],
      ),
    );
  }
}

/// Vertical Pickup -> Drop-off route visualization matching HTML `routeLine()`.
class HciRouteTimeline extends StatelessWidget {
  final String pickup;
  final String dropoff;
  final String pickupLabel;
  final String dropoffLabel;

  const HciRouteTimeline({
    super.key,
    required this.pickup,
    required this.dropoff,
    this.pickupLabel = 'PICKUP',
    this.dropoffLabel = 'DROP-OFF',
  });

  @override
  Widget build(BuildContext context) {
    final p = HciModulePalette.of(context);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(top: 5),
          child: Column(
            children: [
              Container(
                width: 10,
                height: 10,
                decoration: BoxDecoration(
                  color: p.primaryAction,
                  shape: BoxShape.circle,
                ),
              ),
              Container(
                width: 1.5,
                height: 22,
                margin: const EdgeInsets.symmetric(vertical: 3),
                color: p.borderStrong,
              ),
              Container(
                width: 10,
                height: 10,
                decoration: BoxDecoration(
                  color: p.isDark ? HciBrand.cyan : HciBrand.navy,
                  borderRadius: BorderRadius.circular(2.5),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(width: 11),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                pickupLabel,
                style: AppTextStyles.body(
                  size: 10,
                  weight: FontWeight.w700,
                  color: p.textMuted,
                ),
              ),
              const SizedBox(height: 1),
              Text(
                pickup,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: AppTextStyles.body(
                  size: 13,
                  weight: FontWeight.w600,
                  color: p.textPrimary,
                ),
              ),
              const SizedBox(height: 10),
              Text(
                dropoffLabel,
                style: AppTextStyles.body(
                  size: 10,
                  weight: FontWeight.w700,
                  color: p.textMuted,
                ),
              ),
              const SizedBox(height: 1),
              Text(
                dropoff,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: AppTextStyles.body(
                  size: 13,
                  weight: FontWeight.w600,
                  color: p.textPrimary,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// Primary module-gradient CTA button matching `.p-btn-primary`.
class HciPrimaryButton extends StatelessWidget {
  final String label;
  final VoidCallback? onPressed;
  final IconData? icon;
  final bool loading;
  final double height;
  final bool fullWidth;

  const HciPrimaryButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.icon,
    this.loading = false,
    this.height = 46,
    this.fullWidth = true,
  });

  @override
  Widget build(BuildContext context) {
    final p = HciModulePalette.of(context);
    final enabled = onPressed != null && !loading;
    final br = BorderRadius.circular(12);
    return Opacity(
      opacity: enabled ? 1.0 : 0.55,
      child: Container(
        width: fullWidth ? double.infinity : null,
        height: height,
        decoration: BoxDecoration(
          gradient: p.primaryButtonGradient,
          borderRadius: br,
          boxShadow: enabled
              ? [
                  BoxShadow(
                    color: p.primaryAction.withValues(alpha: 0.28),
                    blurRadius: 16,
                    offset: const Offset(0, 6),
                  ),
                ]
              : null,
        ),
        child: Material(
          color: Colors.transparent,
          borderRadius: br,
          child: InkWell(
            onTap: enabled ? onPressed : null,
            borderRadius: br,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Row(
                mainAxisSize: fullWidth ? MainAxisSize.max : MainAxisSize.min,
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  if (loading)
                    const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(
                        strokeWidth: 2.2,
                        color: Colors.white,
                      ),
                    )
                  else ...[
                    if (icon != null) ...[
                      Icon(icon, size: 17, color: Colors.white),
                      const SizedBox(width: 8),
                    ],
                    Flexible(
                      child: Text(
                        label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppTextStyles.display(
                          size: 13.5,
                          weight: FontWeight.w700,
                          color: Colors.white,
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Secondary outlined button matching `.p-btn-secondary`.
class HciSecondaryButton extends StatelessWidget {
  final String label;
  final VoidCallback? onPressed;
  final IconData? icon;
  final double height;
  final bool fullWidth;

  const HciSecondaryButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.icon,
    this.height = 44,
    this.fullWidth = true,
  });

  @override
  Widget build(BuildContext context) {
    final p = HciModulePalette.of(context);
    final br = BorderRadius.circular(12);
    return Container(
      width: fullWidth ? double.infinity : null,
      height: height,
      decoration: BoxDecoration(
        color: p.surface,
        borderRadius: br,
        border: Border.all(color: p.borderStrong, width: 1.4),
      ),
      child: Material(
        color: Colors.transparent,
        borderRadius: br,
        child: InkWell(
          onTap: onPressed,
          borderRadius: br,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14),
            child: Row(
              mainAxisSize: fullWidth ? MainAxisSize.max : MainAxisSize.min,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                if (icon != null) ...[
                  Icon(icon, size: 16, color: p.textPrimary),
                  const SizedBox(width: 7),
                ],
                Flexible(
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppTextStyles.display(
                      size: 13,
                      weight: FontWeight.w600,
                      color: p.textPrimary,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Restrained destructive button matching `.p-btn-danger`.
class HciDangerButton extends StatelessWidget {
  final String label;
  final VoidCallback? onPressed;
  final IconData? icon;
  final double height;

  const HciDangerButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.icon,
    this.height = 44,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = HciModulePalette.of(context).isDark;
    final bg = isDark ? const Color(0x33DC2626) : const Color(0xFFFFF0F0);
    final fg = isDark ? const Color(0xFFFCA5A5) : const Color(0xFFDC2626);
    final brColor = isDark ? const Color(0x59F87171) : const Color(0xFFFECACA);
    final br = BorderRadius.circular(12);

    return Container(
      width: double.infinity,
      height: height,
      decoration: BoxDecoration(
        color: bg,
        borderRadius: br,
        border: Border.all(color: brColor),
      ),
      child: Material(
        color: Colors.transparent,
        borderRadius: br,
        child: InkWell(
          onTap: onPressed,
          borderRadius: br,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                if (icon != null) ...[
                  Icon(icon, size: 16, color: fg),
                  const SizedBox(width: 7),
                ],
                Text(
                  label,
                  style: AppTextStyles.display(
                    size: 13,
                    weight: FontWeight.w700,
                    color: fg,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Pill-style segmented tab strip matching `.p-chip` segmented controls.
class HciSegmentedTabs extends StatelessWidget {
  final List<String> tabs;
  final int selectedIndex;
  final ValueChanged<int> onChanged;

  const HciSegmentedTabs({
    super.key,
    required this.tabs,
    required this.selectedIndex,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    final p = HciModulePalette.of(context);
    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: p.chip,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: List.generate(tabs.length, (i) {
          final active = i == selectedIndex;
          return Expanded(
            child: GestureDetector(
              onTap: () => onChanged(i),
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 160),
                padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 6),
                decoration: BoxDecoration(
                  color: active ? p.surface : Colors.transparent,
                  borderRadius: BorderRadius.circular(9),
                  boxShadow: active
                      ? [
                          BoxShadow(
                            color: p.shadowColor,
                            blurRadius: 6,
                            offset: const Offset(0, 1),
                          ),
                        ]
                      : null,
                ),
                child: Text(
                  tabs[i],
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.center,
                  style: AppTextStyles.body(
                    size: 12,
                    weight: FontWeight.w600,
                    color: active ? p.textPrimary : p.textMuted,
                  ),
                ),
              ),
            ),
          );
        }),
      ),
    );
  }
}

class HciNavItem {
  final IconData icon;
  final IconData activeIcon;
  final String label;
  final int badgeCount;

  const HciNavItem({
    required this.icon,
    required this.activeIcon,
    required this.label,
    this.badgeCount = 0,
  });
}

/// Pill-indicator module bottom navigation matching `.p-nav`.
class HciBottomNavBar extends StatelessWidget {
  final List<HciNavItem> items;
  final int currentIndex;
  final ValueChanged<int> onTap;

  const HciBottomNavBar({
    super.key,
    required this.items,
    required this.currentIndex,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final p = HciModulePalette.of(context);
    return Container(
      decoration: BoxDecoration(
        color: p.navSurface,
        border: Border(top: BorderSide(color: p.border, width: 1)),
        boxShadow: [
          BoxShadow(
            color: p.isDark
                ? const Color(0x40000000)
                : const Color(0x0A0D2342),
            blurRadius: 16,
            offset: const Offset(0, -4),
          ),
        ],
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 7),
          child: Row(
            children: List.generate(items.length, (i) {
              final item = items[i];
              final active = i == currentIndex;
              return Expanded(
                child: InkWell(
                  onTap: () => onTap(i),
                  borderRadius: BorderRadius.circular(12),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 4),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Stack(
                          clipBehavior: Clip.none,
                          children: [
                            AnimatedContainer(
                              duration: const Duration(milliseconds: 160),
                              width: 42,
                              height: 28,
                              decoration: BoxDecoration(
                                color: active ? p.accentSoft : Colors.transparent,
                                borderRadius: BorderRadius.circular(999),
                              ),
                              child: Icon(
                                active ? item.activeIcon : item.icon,
                                size: 18,
                                color: active ? p.accent : p.textMuted,
                              ),
                            ),
                            if (item.badgeCount > 0)
                              Positioned(
                                right: 2,
                                top: -2,
                                child: Container(
                                  width: 8,
                                  height: 8,
                                  decoration: const BoxDecoration(
                                    color: HciBrand.coral,
                                    shape: BoxShape.circle,
                                  ),
                                ),
                              ),
                          ],
                        ),
                        const SizedBox(height: 3),
                        Text(
                          item.label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: AppTextStyles.body(
                            size: 10.5,
                            weight: FontWeight.w600,
                            color: active ? p.accent : p.textMuted,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              );
            }),
          ),
        ),
      ),
    );
  }
}

/// Labeled form field helper matching HTML form typography & input chrome.
class HciLabeledField extends StatelessWidget {
  final String label;
  final Widget child;
  final Widget? labelTrailing;
  final String? helperText;

  const HciLabeledField({
    super.key,
    required this.label,
    required this.child,
    this.labelTrailing,
    this.helperText,
  });

  @override
  Widget build(BuildContext context) {
    final p = HciModulePalette.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                label,
                style: AppTextStyles.body(
                  size: 12,
                  weight: FontWeight.w600,
                  color: p.textPrimary,
                ),
              ),
            ),
            ?labelTrailing,
          ],
        ),
        const SizedBox(height: 6),
        child,
        if (helperText != null) ...[
          const SizedBox(height: 4),
          Text(
            helperText!,
            style: AppTextStyles.body(size: 11, color: p.textMuted),
          ),
        ],
      ],
    );
  }
}

/// Responsive layout wrapper respecting Mobile (<600), Tablet (600-1000), Desktop (>=1000).
class HciResponsiveContainer extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry? padding;

  const HciResponsiveContainer({
    super.key,
    required this.child,
    this.padding,
  });

  @override
  Widget build(BuildContext context) {
    final w = Responsive.w(context);
    final maxW = w >= 1000 ? 1040.0 : (w >= 600 ? 740.0 : double.infinity);
    return Center(
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: maxW),
        child: padding != null ? Padding(padding: padding!, child: child) : child,
      ),
    );
  }
}
