// lib/main.dart  — v6 (Splash matches brand reference: pin-mark logo,
// AXION / TRACK / TECHNOLOGY lockup, two-tone tagline, animated route
// illustration with truck + pin, step indicator footer)
//
// v6 adds Android TV support: orientation locking is skipped on TV, and the
// whole app is wrapped in TvViewport so every route picks up the larger
// 10-foot type scale. See lib/utils/tv.dart.
import 'package:firebase_crashlytics/firebase_crashlytics.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'dart:ui';

import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'services/app_state.dart';
import 'utils/theme.dart';
import 'utils/tv.dart';
import 'screens/login_screen.dart';
import 'screens/home_screen.dart';
import 'screens/secondary_screens.dart'; // For SettingsScreen
import 'package:firebase_core/firebase_core.dart';
import 'firebase_options.dart';
import 'services/push_notification_service.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // Initialize Firebase — Android/iOS/macOS only.
  //
  // firebase_core has no Windows implementation, so calling initializeApp on a
  // desktop build throws before the first frame and the app dies on a red
  // screen. Everything Firebase powers (push notifications) is mobile-only, so
  // skipping it on desktop costs nothing and lets the same source run under
  // `flutter run -d windows` for TV-layout testing.
  final supportsFirebase = defaultTargetPlatform == TargetPlatform.android ||
      defaultTargetPlatform == TargetPlatform.iOS ||
      defaultTargetPlatform == TargetPlatform.macOS;
  if (supportsFirebase) {
    await Firebase.initializeApp(
      options: DefaultFirebaseOptions.currentPlatform,
    );

    // Initialize the Push Notification background handler
    PushNotificationService.initializeBackgroundHandler();

    // Crash telemetry. Enabled only after Firebase init succeeded, and
    // guarded: a Crashlytics misconfiguration must never be the reason the
    // app dies on a red screen before the first frame.
    try {
      await FirebaseCrashlytics.instance
          .setCrashlyticsCollectionEnabled(!kDebugMode);
      // Route framework and uncaught platform errors into Crashlytics so we
      // actually see the production failures instead of only a user report.
      final crashlytics = FirebaseCrashlytics.instance;

      final priorOnError = FlutterError.onError;
      FlutterError.onError = (details) {
        crashlytics.recordFlutterFatalError(details);
        priorOnError?.call(details);
      };

      PlatformDispatcher.instance.onError = (error, stack) {
        crashlytics.recordError(error, stack, fatal: true);
        return false;
      };
    } catch (e) {
      debugPrint('[Crashlytics] disabled: $e');
    }
  }

  // Probe for Android TV *before* touching orientation. TV panels are
  // landscape-only; leaving a portrait lock in place there produces a rotated
  // or clipped UI on most boxes.
  final isTv = await TvPlatform.probe();
  if (!isTv) {
    SystemChrome.setPreferredOrientations(
        [DeviceOrientation.portraitUp, DeviceOrientation.portraitDown]);
  } else {
    // Let the TV decide the orientation rather than pinning one.
    SystemChrome.setPreferredOrientations(DeviceOrientation.values);
  }

  runApp(
    ChangeNotifierProvider(create: (_) => AppState(), child: const AxionTrackApp()),
  );
}

/// Global navigator key so non-widget code (AppState) can react to a session
/// that expired mid-flight by routing back to the login screen. Without this,
/// a 401 was invisible: the only place `AppState.error` is rendered is
/// LoginScreen, so an expired token left the user staring at a frozen dashboard.
final GlobalKey<NavigatorState> navigatorKey = GlobalKey<NavigatorState>();

class AxionTrackApp extends StatelessWidget {
  const AxionTrackApp({super.key});

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();

    // Redirect to login once the token is rejected. Deferred to the end of the
    // frame because this runs during build, and pushing a route from build is
    // illegal.
    if (state.sessionExpired) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final nav = navigatorKey.currentState;
        if (nav == null) return;
        nav.pushNamedAndRemoveUntil('/login', (route) => false);
        state.acknowledgeSessionExpiry();
      });
    }

    return MaterialApp(
      title: 'Axion Track',
      navigatorKey: navigatorKey,
      theme: AppTheme.theme,
      darkTheme: AppTheme.darkTheme,
      themeMode: state.themeMode,
      debugShowCheckedModeBanner: false,
      // MaterialApp.builder runs inside the MediaQuery that WidgetsApp
      // installs, so overriding it here applies to every route — home and
      // anything pushed on top of it.
      builder: (context, child) => TvViewport(child: child ?? const SizedBox.shrink()),
      home: const _SplashRouter(),
      routes: {
        '/login': (_) => const LoginScreen(),
        '/home':  (_) => const HomeScreen(),
        '/settings': (_) => const SettingsScreen(),
      },
    );
  }
}

class _SplashRouter extends StatefulWidget {
  const _SplashRouter();
  @override
  State<_SplashRouter> createState() => _SplashRouterState();
}

class _SplashRouterState extends State<_SplashRouter> with TickerProviderStateMixin {
  // Entrance sequence: logo -> wordmark -> tagline -> subtitle -> map -> route draw
  late final AnimationController _ctrl;
  // Continuous GPS pulse on the pin marker
  late final AnimationController _pulseCtrl;

  static const _entranceDuration = Duration(milliseconds: 1800);

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(vsync: this, duration: _entranceDuration)..forward();
    _pulseCtrl = AnimationController(vsync: this, duration: const Duration(milliseconds: 1400))..repeat();
    _init();
  }

  double _stage(double start, double end) =>
      ((_ctrl.value - start) / (end - start)).clamp(0.0, 1.0);

  Future<void> _init() async {
    final state = context.read<AppState>();
    final minDelay = Future.delayed(_entranceDuration + const Duration(milliseconds: 200));

    // Wait for persisted prefs (rememberMe, biometricEnabled, etc.) to
    // finish loading before deciding how to proceed — these load async and
    // aren't guaranteed ready yet just because the widget built.
    await state.ready;

    bool loggedIn = false;
    if (state.rememberMe) {
      // Skip the biometric gate on TV — there is no fingerprint hardware, and
      // gating auto-login behind a prompt that can never succeed would lock
      // the user out of the app entirely.
      if (!state.tvMode && state.biometricEnabled && state.biometricAvailable) {
        // Gate the stored session behind a biometric scan. On failure or
        // cancellation, fall through to manual login WITHOUT touching the
        // stored token, so the next successful scan can still resume it.
        final unlocked = await state.authenticateWithBiometrics(reason: 'Unlock Axion Track');
        if (unlocked) loggedIn = await state.tryAutoLogin();
      } else {
        loggedIn = await state.tryAutoLogin();
      }
    }

    await minDelay;
    if (!mounted) return;
    Navigator.pushReplacementNamed(context, loggedIn ? '/home' : '/login');
  }

  @override
  void dispose() {
    _ctrl.dispose();
    _pulseCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    body: Container(
      decoration: const BoxDecoration(color: AppColors.navy),
      child: Stack(fit: StackFit.expand, children: [
        // Ambient glow blobs, same treatment as the rest of the app
        Positioned(top: -100, right: -80, child: IgnorePointer(child: Container(
          width: 300, height: 300,
          decoration: BoxDecoration(shape: BoxShape.circle, gradient: AppGradients.ambientGlow(opacity: 0.30)),
        ))),
        Positioned(bottom: -120, left: -90, child: IgnorePointer(child: Container(
          width: 320, height: 320,
          decoration: BoxDecoration(shape: BoxShape.circle, gradient: AppGradients.ambientCyan(opacity: 0.20)),
        ))),

        AnimatedBuilder(
          animation: Listenable.merge([_ctrl, _pulseCtrl]),
          builder: (context, _) {
            final logoT     = Curves.easeOutBack.transform(_stage(0.00, 0.28));
            final wordT     = Curves.easeOut.transform(_stage(0.20, 0.45));
            final tagT      = Curves.easeOut.transform(_stage(0.38, 0.60));
            final subT      = Curves.easeOut.transform(_stage(0.52, 0.70));
            final mapT      = Curves.easeOut.transform(_stage(0.55, 0.78));
            final routeT    = Curves.easeInOut.transform(_stage(0.62, 1.00));
            final footerT   = Curves.easeOut.transform(_stage(0.75, 0.95));

            // The fixed-height Column below does not fit a 1080p TV panel at
            // 320dpi (~540 logical px) once the TV type scale is applied.
            // Lay the content out against the available height instead, and
            // scroll if even the compact form doesn't fit — an overflow here
            // throws in release and blanks the splash on TV.
            return LayoutBuilder(builder: (context, constraints) {
              final short = constraints.maxHeight < 720;
              final artHeight = short ? 140.0 : 230.0;

              return SafeArea(
                child: SingleChildScrollView(
                  child: ConstrainedBox(
                    constraints: BoxConstraints(minHeight: constraints.maxHeight),
                    child: IntrinsicHeight(
                      child: Column(children: [
                        const Spacer(flex: 3),

                        // ── Logo mark ──
                        Opacity(opacity: logoT, child: Transform.scale(
                          scale: 0.7 + 0.3 * logoT,
                          child: const _LogoMark(),
                        )),
                        const SizedBox(height: 20),

                        // ── AXION / TRACK / TECHNOLOGY lockup ──
                        Opacity(opacity: wordT, child: Transform.translate(
                          offset: Offset(0, (1 - wordT) * 10),
                          child: const _Wordmark(),
                        )),
                        const SizedBox(height: 28),

                        // ── Tagline ──
                        Opacity(opacity: tagT, child: Transform.translate(
                          offset: Offset(0, (1 - tagT) * 10),
                          child: const _Tagline(),
                        )),
                        const SizedBox(height: 12),

                        // ── Subtitle ──
                        Opacity(opacity: subT, child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 48),
                          child: Text(
                            'Real-time GPS tracking and smart fleet management — all in one place.',
                            textAlign: TextAlign.center,
                            style: TextStyle(fontSize: 13, height: 1.4, color: Colors.white.withOpacity(0.55), fontWeight: FontWeight.w500),
                          ),
                        )),

                        const Spacer(flex: 3),

                        // ── Route illustration ──
                        Opacity(opacity: mapT, child: SizedBox(
                          height: artHeight,
                          width: double.infinity,
                          child: _RouteIllustration(routeProgress: routeT, pulse: _pulseCtrl.value),
                        )),

                        const Spacer(flex: 2),

                        // ── Step indicator + footer ──
                        Opacity(opacity: footerT, child: Column(children: [
                          Row(mainAxisSize: MainAxisSize.min, children: [
                            Container(width: 30, height: 3,
                              decoration: BoxDecoration(color: AppColors.electricBlue, borderRadius: BorderRadius.circular(2))),
                            const SizedBox(width: 6),
                            Container(width: 16, height: 3,
                              decoration: BoxDecoration(color: Colors.white.withOpacity(0.18), borderRadius: BorderRadius.circular(2))),
                          ]),
                          const SizedBox(height: 12),
                          Text('Powering Smarter Fleets',
                            style: TextStyle(fontSize: 12, color: Colors.white.withOpacity(0.4), fontWeight: FontWeight.w500)),
                        ])),
                        const SizedBox(height: 28),
                      ]),
                    ),
                  ),
                ),
              );
            });
          },
        ),
      ]),
    ),
  );
}

// ── Logo mark: gradient "A" pin-mark ────────────────────────────────────────
class _LogoMark extends StatelessWidget {
  const _LogoMark();
  @override
  Widget build(BuildContext context) => SizedBox(
    width: 96, height: 82,
    child: Stack(alignment: Alignment.center, children: [
      CustomPaint(size: const Size(96, 82), painter: _TrianglePainter()),
      const Positioned(bottom: 15, child: Icon(Icons.location_on_rounded, color: AppColors.navy, size: 18)),
    ]),
  );
}

class _TrianglePainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final cx = size.width / 2;
    final shader = const LinearGradient(
      begin: Alignment.topCenter, end: Alignment.bottomCenter,
      colors: [AppColors.electricBlue, AppColors.cyan],
    ).createShader(Rect.fromLTWH(0, 0, size.width, size.height));
    final paint = Paint()
      ..shader = shader
      ..style = PaintingStyle.fill;

    final left = Path()
      ..moveTo(cx, 0)
      ..lineTo(cx - 20, 20)
      ..lineTo(0, size.height)
      ..lineTo(18, size.height)
      ..lineTo(cx - 4, 27)
      ..close();
    final right = Path()
      ..moveTo(cx, 0)
      ..lineTo(cx + 20, 20)
      ..lineTo(size.width, size.height)
      ..lineTo(size.width - 18, size.height)
      ..lineTo(cx + 4, 27)
      ..close();

    canvas.drawShadow(left, Colors.black.withOpacity(0.4), 6, false);
    canvas.drawShadow(right, Colors.black.withOpacity(0.4), 6, false);
    canvas.drawPath(left, paint);
    canvas.drawPath(right, paint);
  }

  @override
  bool shouldRepaint(covariant _TrianglePainter oldDelegate) => false;
}

// ── Wordmark: AXION / — TRACK — / TECHNOLOGY ────────────────────────────────
class _Wordmark extends StatelessWidget {
  const _Wordmark();
  @override
  Widget build(BuildContext context) => Column(children: [
    const Text('AXION',
      style: TextStyle(fontSize: 34, fontWeight: FontWeight.w900, color: Colors.white,
        letterSpacing: 2, fontFamily: 'Inter')),
    const SizedBox(height: 6),
    Row(mainAxisSize: MainAxisSize.min, children: [
      Container(width: 26, height: 1, color: AppColors.electricBlue.withOpacity(0.5)),
      const Padding(
        padding: EdgeInsets.symmetric(horizontal: 10),
        child: Text('TRACK',
          style: TextStyle(fontSize: 19, fontWeight: FontWeight.w800, color: AppColors.electricBlue,
            letterSpacing: 6, fontFamily: 'Inter')),
      ),
      Container(width: 26, height: 1, color: AppColors.electricBlue.withOpacity(0.5)),
    ]),
    const SizedBox(height: 8),
    Text('TECHNOLOGY',
      style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: Colors.white.withOpacity(0.4),
        letterSpacing: 4, fontFamily: 'Inter')),
  ]);
}

// ── Tagline: two lines, alternating white/blue ──────────────────────────────
class _Tagline extends StatelessWidget {
  const _Tagline();
  static const _base = TextStyle(fontSize: 22, fontWeight: FontWeight.w700, color: Colors.white, fontFamily: 'Inter');
  static const _accent = TextStyle(fontSize: 22, fontWeight: FontWeight.w700, color: AppColors.brightBlue, fontFamily: 'Inter');

  @override
  Widget build(BuildContext context) => Column(children: [
    RichText(textAlign: TextAlign.center, text: const TextSpan(children: [
      TextSpan(text: 'Track ', style: _base),
      TextSpan(text: 'Smarter.', style: _accent),
    ])),
    RichText(textAlign: TextAlign.center, text: const TextSpan(children: [
      TextSpan(text: 'Move ', style: _base),
      TextSpan(text: 'Safer. ', style: _accent),
      TextSpan(text: 'Grow ', style: _base),
      TextSpan(text: 'Faster.', style: _accent),
    ])),
  ]);
}

// ── Route illustration: grid + glowing zigzag route + truck + pin ──────────
class _RouteIllustration extends StatelessWidget {
  final double routeProgress;
  final double pulse;
  const _RouteIllustration({required this.routeProgress, required this.pulse});

  static const _fractions = [
    Offset(0.12, 0.86),
    Offset(0.32, 0.78),
    Offset(0.56, 0.78),
    Offset(0.56, 0.44),
    Offset(0.80, 0.44),
    Offset(0.82, 0.14),
  ];

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (ctx, constraints) {
    final w = constraints.maxWidth;
    final h = constraints.maxHeight;
    final pts = _fractions.map((f) => Offset(f.dx * w, f.dy * h)).toList();

    return Stack(children: [
      CustomPaint(
        size: Size(w, h),
        painter: _RoutePainter(points: pts, progress: routeProgress),
      ),
      Positioned(
        left: pts.first.dx - 24, top: pts.first.dy - 14,
        child: Opacity(opacity: routeProgress > 0.02 ? 1 : 0, child: const _TruckMarker()),
      ),
      Positioned(
        left: pts.last.dx - 18, top: pts.last.dy - 46,
        child: Opacity(
          opacity: routeProgress > 0.9 ? 1 : (routeProgress / 0.9).clamp(0.0, 1.0),
          child: _PinMarker(pulse: pulse),
        ),
      ),
    ]);
  });
}

class _RoutePainter extends CustomPainter {
  final List<Offset> points;
  final double progress;
  _RoutePainter({required this.points, required this.progress});

  @override
  void paint(Canvas canvas, Size size) {
    // Faint perspective grid, purely decorative
    final gridPaint = Paint()
      ..color = Colors.white.withOpacity(0.05)
      ..strokeWidth = 1;
    for (double x = 0; x <= size.width; x += size.width / 7) {
      canvas.drawLine(Offset(x, 0), Offset(x - size.width * 0.22, size.height), gridPaint);
    }
    for (double y = 0; y <= size.height; y += size.height / 5) {
      canvas.drawLine(Offset(0, y), Offset(size.width, y - size.height * 0.12), gridPaint);
    }

    if (points.length < 2 || progress <= 0) return;
    final path = Path()..moveTo(points.first.dx, points.first.dy);
    for (final p in points.skip(1)) {
      path.lineTo(p.dx, p.dy);
    }

    final metrics = path.computeMetrics().toList();
    if (metrics.isEmpty) return;
    final totalLen = metrics.fold<double>(0, (a, m) => a + m.length);
    final targetLen = totalLen * progress.clamp(0.0, 1.0);

    final partial = Path();
    double consumed = 0;
    for (final m in metrics) {
      if (consumed >= targetLen) break;
      final take = (targetLen - consumed).clamp(0.0, m.length);
      partial.addPath(m.extractPath(0, take), Offset.zero);
      consumed += m.length;
    }

    final glowPaint = Paint()
      ..color = AppColors.electricBlue.withOpacity(0.5)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 10
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 8);
    canvas.drawPath(partial, glowPaint);

    final corePaint = Paint()
      ..color = AppColors.brightBlue
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    canvas.drawPath(partial, corePaint);
  }

  @override
  bool shouldRepaint(covariant _RoutePainter oldDelegate) =>
      oldDelegate.progress != progress || oldDelegate.points != points;
}

class _TruckMarker extends StatelessWidget {
  const _TruckMarker();
  @override
  Widget build(BuildContext context) => SizedBox(
    width: 48, height: 34,
    child: Stack(clipBehavior: Clip.none, children: [
      Icon(Icons.local_shipping_rounded, size: 32, color: const Color(0xFF64748B).withOpacity(0.9)),
      Positioned(left: 2, bottom: 2, child: Container(width: 4, height: 4,
        decoration: BoxDecoration(color: AppColors.criticalRed, shape: BoxShape.circle,
          boxShadow: [BoxShadow(color: AppColors.criticalRed.withOpacity(0.7), blurRadius: 4)]))),
      Positioned(left: 10, bottom: 2, child: Container(width: 4, height: 4,
        decoration: BoxDecoration(color: AppColors.criticalRed, shape: BoxShape.circle,
          boxShadow: [BoxShadow(color: AppColors.criticalRed.withOpacity(0.7), blurRadius: 4)]))),
    ]),
  );
}

class _PinMarker extends StatelessWidget {
  final double pulse;
  const _PinMarker({required this.pulse});
  @override
  Widget build(BuildContext context) => SizedBox(
    width: 40, height: 50,
    child: Stack(alignment: Alignment.bottomCenter, children: [
      // Pulsing GPS ring
      Positioned(bottom: 2, child: Opacity(
        opacity: (1 - pulse) * 0.5,
        child: Container(
          width: 14 + pulse * 26, height: 14 + pulse * 26,
          decoration: BoxDecoration(shape: BoxShape.circle, color: AppColors.electricBlue),
        ),
      )),
      Positioned(bottom: 2, child: Container(width: 10, height: 10,
        decoration: const BoxDecoration(shape: BoxShape.circle, color: AppColors.electricBlue))),
      // Pin
      Positioned(bottom: 6, child: Icon(Icons.location_on_rounded, size: 34, color: AppColors.electricBlue,
        shadows: [Shadow(color: AppColors.electricBlue.withOpacity(0.6), blurRadius: 12)])),
    ]),
  );
}
