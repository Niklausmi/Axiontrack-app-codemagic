// lib/widgets/glass_widgets.dart
// AXION TRACK premium glassmorphism component system.
// Frosted glass surfaces with layered depth (§32 of the design brief):
//   Level 1 — Navigation   Level 2 — Cards
//   Level 3 — Floating sheets   Level 4 — Critical overlays/modals
import 'dart:ui';
import 'package:flutter/material.dart';
import '../utils/theme.dart';
import '../utils/tv.dart';

enum GlassLevel { nav, card, sheet, modal }

class _GlassSpec {
  final double blurSigma;
  final double opacityDark;
  final double opacityLight;
  final double borderOpacity;
  const _GlassSpec(this.blurSigma, this.opacityDark, this.opacityLight, this.borderOpacity);
}

const _glassSpecs = {
  GlassLevel.nav:   _GlassSpec(24, 0.22, 0.45, 0.16),
  GlassLevel.card:  _GlassSpec(20, 0.16, 0.38, 0.14),
  GlassLevel.sheet: _GlassSpec(28, 0.26, 0.50, 0.18),
  GlassLevel.modal: _GlassSpec(32, 0.32, 0.60, 0.20),
};

/// The core frosted-glass surface. Wrap any content in this instead of
/// [Card]/[Container] to get the layered, blurred, softly-bordered look
/// from the design brief. Automatically adapts to light/dark theme.
class GlassCard extends StatelessWidget {
  final Widget child;
  final GlassLevel level;
  final double radius;
  final EdgeInsetsGeometry padding;
  final EdgeInsetsGeometry? margin;
  final VoidCallback? onTap;
  final Color? glowColor;
  final double glowOpacity;

  const GlassCard({
    super.key,
    required this.child,
    this.level = GlassLevel.card,
    this.radius = AppRadius.card,
    this.padding = const EdgeInsets.all(AppSpacing.md),
    this.margin,
    this.onTap,
    this.glowColor,
    this.glowOpacity = 0.18,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final spec = _glassSpecs[level]!;
    final baseSurface = isDark ? AppColors.surfaceDark : Colors.white;
    final fillOpacity = isDark ? spec.opacityDark : spec.opacityLight;
    final borderColor = (isDark ? Colors.white : AppColors.navy)
        .withOpacity(spec.borderOpacity);

    Widget content = ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: spec.blurSigma, sigmaY: spec.blurSigma),
        child: Container(
          padding: padding,
          decoration: BoxDecoration(
            color: baseSurface.withOpacity(fillOpacity),
            borderRadius: BorderRadius.circular(radius),
            border: Border.all(color: borderColor, width: 1),
            boxShadow: [
              BoxShadow(
                color: (isDark ? Colors.black : const Color(0xFF1A2B4C)).withOpacity(isDark ? 0.35 : 0.08),
                blurRadius: 24,
                offset: const Offset(0, 10),
              ),
              // Inner highlight — top edge catches light like real glass
              if (isDark)
                BoxShadow(
                  color: Colors.white.withOpacity(0.03),
                  blurRadius: 1,
                  spreadRadius: 0.5,
                  offset: const Offset(0, -1),
                ),
            ],
          ),
          child: child,
        ),
      ),
    );

    if (glowColor != null) {
      content = Container(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(radius),
          boxShadow: [
            BoxShadow(
              color: glowColor!.withOpacity(glowOpacity),
              blurRadius: 32,
              spreadRadius: -4,
            ),
          ],
        ),
        child: content,
      );
    }

    if (onTap != null) {
      content = _PressableScale(
        onTap: onTap!,
        radius: radius,
        child: content,
      );
    }

    return margin != null ? Padding(padding: margin!, child: content) : content;
  }
}

/// Wraps a tappable glass card: D-pad focusable on TV, press-to-scale on touch.
///
/// Keeping this in one place is what makes the whole glass component set
/// remotely navigable — [GlassCard] is the primary tap target on the
/// dashboard, vehicles list, alerts feed, geofences and the settings rows, so
/// making it focusable covers the large majority of the app's ~100 tap sites
/// without touching each screen.
class _PressableScale extends StatelessWidget {
  final Widget child;
  final VoidCallback onTap;

  /// Radius of the TV focus ring, matched to the card's own corner radius.
  final double radius;

  const _PressableScale({
    required this.child,
    required this.onTap,
    this.radius = AppRadius.card,
  });

  @override
  Widget build(BuildContext context) {
    if (TvPlatform.isTv) {
      // TvFocusable renders the ring and its own (slight) focus scale, so the
      // touch press animation below is inert on TV and simply passes through.
      return TvFocusable(
        ringRadius: radius,
        focusScale: 1.02,
        onActivate: onTap,
        child: _PressableTouch(onTap: onTap, child: child),
      );
    }
    return _PressableTouch(onTap: onTap, child: child);
  }
}

/// Touch-only press feedback (§29 of the brief).
class _PressableTouch extends StatefulWidget {
  final Widget child;
  final VoidCallback onTap;
  const _PressableTouch({required this.child, required this.onTap});

  @override
  State<_PressableTouch> createState() => _PressableTouchState();
}

class _PressableTouchState extends State<_PressableTouch> {
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: widget.onTap,
      onTapDown: (_) => setState(() => _pressed = true),
      onTapUp: (_) => setState(() => _pressed = false),
      onTapCancel: () => setState(() => _pressed = false),
      child: AnimatedScale(
        scale: _pressed ? 0.97 : 1.0,
        duration: AppMotion.fast,
        curve: AppMotion.easeOut,
        child: widget.child,
      ),
    );
  }
}

/// Full-screen ambient background: deep navy/off-white base plus soft
/// blurred blue/cyan glow blobs, mirroring the web app's AmbientBackground.
/// Place once behind a Scaffold's body (e.g. in a Stack) per screen.
class AmbientBackground extends StatelessWidget {
  final Widget child;
  const AmbientBackground({super.key, required this.child});

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Stack(
      fit: StackFit.expand,
      children: [
        Container(color: isDark ? AppColors.navy : AppColors.background),
        Positioned(
          top: -120, right: -80,
          child: _glowBlob(AppGradients.ambientGlow(opacity: isDark ? 0.28 : 0.12), 320),
        ),
        Positioned(
          bottom: -140, left: -100,
          child: _glowBlob(AppGradients.ambientCyan(opacity: isDark ? 0.20 : 0.08), 340),
        ),
        child,
      ],
    );
  }

  Widget _glowBlob(Gradient gradient, double size) => IgnorePointer(
    child: Container(
      width: size, height: size,
      decoration: BoxDecoration(shape: BoxShape.circle, gradient: gradient),
    ),
  );
}

/// Animated pulsing dot used for live/running status and GPS markers.
class GlowDot extends StatefulWidget {
  final Color color;
  final double size;
  const GlowDot({super.key, required this.color, this.size = 8});

  @override
  State<GlowDot> createState() => _GlowDotState();
}

class _GlowDotState extends State<GlowDot> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this, duration: const Duration(milliseconds: 1400),
  )..repeat();

  @override
  void dispose() { _c.dispose(); super.dispose(); }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _c,
      builder: (_, __) {
        final t = _c.value;
        return SizedBox(
          width: widget.size * 3, height: widget.size * 3,
          child: Stack(alignment: Alignment.center, children: [
            Opacity(
              opacity: (1 - t).clamp(0.0, 1.0) * 0.5,
              child: Container(
                width: widget.size * (1 + t * 2), height: widget.size * (1 + t * 2),
                decoration: BoxDecoration(shape: BoxShape.circle, color: widget.color),
              ),
            ),
            Container(
              width: widget.size, height: widget.size,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: widget.color,
                boxShadow: [BoxShadow(color: widget.color.withOpacity(0.7), blurRadius: widget.size)],
              ),
            ),
          ]),
        );
      },
    );
  }
}

/// Small uppercase label chip, e.g. status badges inside glass cards.
class GlassLabel extends StatelessWidget {
  final String text;
  final Color color;
  const GlassLabel({super.key, required this.text, required this.color});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: color.withOpacity(0.14),
        borderRadius: BorderRadius.circular(AppRadius.pill),
        border: Border.all(color: color.withOpacity(0.3)),
      ),
      child: Text(
        text.toUpperCase(),
        style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, letterSpacing: 0.6, color: color),
      ),
    );
  }
}

/// Reusable empty state (§34 of the brief) — icon, headline, subtext, and
/// an optional action button, on a glass card.
class GlassEmptyState extends StatelessWidget {
  final IconData icon;
  final String title;
  final String subtitle;
  final String? actionLabel;
  final VoidCallback? onAction;
  const GlassEmptyState({
    super.key, required this.icon, required this.title, required this.subtitle,
    this.actionLabel, this.onAction,
  });

  @override
  Widget build(BuildContext context) {
    return Center(child: Padding(
      padding: const EdgeInsets.all(32),
      child: GlassCard(
        radius: AppRadius.cardLg,
        padding: const EdgeInsets.all(28),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Container(
            width: 64, height: 64,
            decoration: BoxDecoration(color: AppColors.electricBlue.withOpacity(0.12), shape: BoxShape.circle),
            child: Icon(icon, size: 30, color: AppColors.electricBlue)),
          const SizedBox(height: 16),
          Text(title, textAlign: TextAlign.center, style: AppText.subheading(context).copyWith(fontSize: 16)),
          const SizedBox(height: 6),
          Text(subtitle, textAlign: TextAlign.center, style: AppText.body(context).copyWith(fontSize: 13)),
          if (actionLabel != null && onAction != null) ...[
            const SizedBox(height: 18),
            ElevatedButton(onPressed: onAction, child: Text(actionLabel!)),
          ],
        ]),
      ),
    ));
  }
}

/// Reusable error state (§36 of the brief) — for connection/load failures,
/// with a Retry action.
class GlassErrorState extends StatelessWidget {
  final String title;
  final String message;
  final VoidCallback onRetry;
  const GlassErrorState({super.key, required this.title, required this.message, required this.onRetry});

  @override
  Widget build(BuildContext context) {
    return Center(child: Padding(
      padding: const EdgeInsets.all(32),
      child: GlassCard(
        radius: AppRadius.cardLg,
        glowColor: AppColors.criticalRed,
        glowOpacity: 0.12,
        padding: const EdgeInsets.all(28),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Container(
            width: 64, height: 64,
            decoration: BoxDecoration(color: AppColors.criticalRed.withOpacity(0.12), shape: BoxShape.circle),
            child: const Icon(Icons.wifi_off_rounded, size: 30, color: AppColors.criticalRed)),
          const SizedBox(height: 16),
          Text(title, textAlign: TextAlign.center, style: AppText.subheading(context).copyWith(fontSize: 16)),
          const SizedBox(height: 6),
          Text(message, textAlign: TextAlign.center, style: AppText.body(context).copyWith(fontSize: 13)),
          const SizedBox(height: 18),
          ElevatedButton.icon(
            onPressed: onRetry,
            icon: const Icon(Icons.refresh_rounded, size: 16),
            label: const Text('Try Again'),
          ),
        ]),
      ),
    ));
  }
}

/// Wraps a subtree so theme (light/dark) changes cross-fade smoothly
/// instead of flashing instantly (§28 of brief). Wrap MaterialApp's home /
/// each screen's Scaffold content in this.
class AnimatedThemeSwitcher extends StatelessWidget {
  final Widget child;
  const AnimatedThemeSwitcher({super.key, required this.child});

  @override
  Widget build(BuildContext context) {
    return AnimatedTheme(
      data: Theme.of(context),
      duration: AppMotion.complex,
      curve: AppMotion.easeOut,
      child: AnimatedSwitcher(
        duration: AppMotion.standard,
        child: KeyedSubtree(key: ValueKey(Theme.of(context).brightness), child: child),
      ),
    );
  }
}
