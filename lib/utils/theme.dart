// lib/utils/theme.dart — v4 (AXION TRACK premium glassmorphism design system)
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../models/api_models.dart';

/// ─────────────────────────────────────────────────────────────────────────
/// BRAND PALETTE
/// Deep navy / electric blue premium fleet-intelligence identity.
/// Legacy names (primary, background, card, text1-4, running/stopped/...,
/// forStatus, bgForStatus) are kept so all existing screens keep compiling
/// and instantly inherit the new palette. New dedicated tokens (AppRadius,
/// AppSpacing, AppMotion, AppGradients, GlassColors) are additive.
/// ─────────────────────────────────────────────────────────────────────────
class AppColors {
  // ── Brand core ────────────────────────────────────────────────────────
  static const navy        = Color(0xFF050B18); // deep navy — dark bg
  static const surfaceNavy = Color(0xFF0B1426); // dark surface
  static const surfaceNavy2 = Color(0xFF111D32); // secondary dark surface
  static const electricBlue = Color(0xFF1769FF);
  static const brightBlue   = Color(0xFF3D8BFF);
  static const cyan         = Color(0xFF26C6FF);
  static const successGreen = Color(0xFF18D889);
  static const warningAmber = Color(0xFFFFB020);
  static const criticalRed  = Color(0xFFFF4D67);

  // ── Legacy API (kept so ~600 existing call sites keep compiling) ──────
  // Light mode
  static const primary     = electricBlue;
  static const primaryDark = Color(0xFF0F52D6);
  static const accent      = cyan;
  static const surface     = Color(0xFFFFFFFF);
  static const background  = Color(0xFFF3F6FB);
  static const card        = Color(0xFFFFFFFF);

  // Dark mode equivalents — now the real navy brand palette
  static const surfaceDark     = surfaceNavy2;
  static const backgroundDark  = navy;
  static const cardDark        = surfaceNavy;
  static const dividerDark     = Color(0xFF1E2C46);
  static const text1Dark       = Color(0xFFFAFCFF);
  static const text2Dark       = Color(0xFFD6DFF0);
  static const text3Dark       = Color(0xFFA3B1CC);
  static const text4Dark       = Color(0xFF7C8CAD);

  // Status (mapped onto brand success/warning/critical)
  static const running = successGreen;
  static const stopped = criticalRed;
  static const idle    = warningAmber;
  static const offline = Color(0xFF64748B);
  static const nodata  = Color(0xFF94A3B8);
  static const expired = Color(0xFF8B5CF6);

  // Text (light mode)
  static const text1 = Color(0xFF0A1428);
  static const text2 = Color(0xFF243047);
  static const text3 = Color(0xFF5A6A85);
  static const text4 = Color(0xFF94A3B8);

  // Utility
  static const green  = successGreen;
  static const red    = criticalRed;
  static const orange = warningAmber;
  static const blue   = electricBlue;
  static const purple = expired;
  static const teal   = cyan;
  static const divider = Color(0xFFE6EBF3);

  static Color forStatus(DeviceStatus s) {
    switch (s) {
      case DeviceStatus.running: return running;
      case DeviceStatus.stopped: return stopped;
      case DeviceStatus.idle:    return idle;
      case DeviceStatus.offline: return offline;
      case DeviceStatus.nodata:  return nodata;
      case DeviceStatus.expired: return expired;
    }
  }

  static Color bgForStatus(DeviceStatus s) {
    switch (s) {
      case DeviceStatus.running: return const Color(0xFFDCFCEE);
      case DeviceStatus.stopped: return const Color(0xFFFFE1E6);
      case DeviceStatus.idle:    return const Color(0xFFFFF3DC);
      case DeviceStatus.offline: return const Color(0xFFF1F5F9);
      case DeviceStatus.nodata:  return const Color(0xFFF8FAFC);
      case DeviceStatus.expired: return const Color(0xFFF1EBFF);
    }
  }

  /// Context-aware resolution — new code should prefer these over the
  /// static light-mode getters above so it actually themes with dark mode.
  static Color bg(BuildContext c) => Theme.of(c).brightness == Brightness.dark ? backgroundDark : background;
  static Color surfaceOf(BuildContext c) => Theme.of(c).brightness == Brightness.dark ? surfaceDark : surface;
  static Color cardOf(BuildContext c) => Theme.of(c).brightness == Brightness.dark ? cardDark : card;
  static Color text1Of(BuildContext c) => Theme.of(c).brightness == Brightness.dark ? text1Dark : text1;
  static Color text2Of(BuildContext c) => Theme.of(c).brightness == Brightness.dark ? text2Dark : text2;
  static Color text3Of(BuildContext c) => Theme.of(c).brightness == Brightness.dark ? text3Dark : text3;
  static Color text4Of(BuildContext c) => Theme.of(c).brightness == Brightness.dark ? text4Dark : text4;
  static Color dividerOf(BuildContext c) => Theme.of(c).brightness == Brightness.dark ? dividerDark : divider;

  /// Fill for small inline "inset" chips/boxes (date pickers, quick-select
  /// pills, sensor readout tiles) that sit inside a GlassCard. These used to
  /// be hardcoded to a fixed light color regardless of theme — intentional
  /// for legibility, but it meant literal white boxes showing up in dark
  /// mode. Now they adapt: soft off-white in light mode, a slightly-raised
  /// dark surface (distinct from the translucent card behind it) in dark.
  static Color insetChip(BuildContext c) =>
    Theme.of(c).brightness == Brightness.dark ? const Color(0xFF16233D) : background;
  static Color insetChipBorder(BuildContext c) =>
    Theme.of(c).brightness == Brightness.dark ? Colors.white.withOpacity(0.08) : Colors.transparent;
}

/// ─────────────────────────────────────────────────────────────────────────
/// SPACING — consistent 8px system
/// ─────────────────────────────────────────────────────────────────────────
class AppSpacing {
  static const xs = 4.0;
  static const sm = 8.0;
  static const md = 16.0;
  static const lg = 24.0;
  static const xl = 32.0;
  static const xxl = 40.0;
}

/// ─────────────────────────────────────────────────────────────────────────
/// RADIUS — per glassmorphism spec: 16–24px major cards, 12–18px minor
/// ─────────────────────────────────────────────────────────────────────────
class AppRadius {
  static const chip = 10.0;
  static const small = 14.0;
  static const card = 20.0;
  static const cardLg = 24.0;
  static const sheet = 28.0;
  static const pill = 999.0;
}

/// ─────────────────────────────────────────────────────────────────────────
/// MOTION — coherent animation system (§39 of brief)
/// ─────────────────────────────────────────────────────────────────────────
class AppMotion {
  static const fast = Duration(milliseconds: 180);       // interaction feedback
  static const standard = Duration(milliseconds: 300);   // transitions
  static const complex = Duration(milliseconds: 500);    // sheets, theme switch

  static const easeOut = Curves.easeOutCubic;
  static const spring = Curves.easeOutBack;   // closest built-in "spring" feel
  static const emphasized = Curves.easeOutQuint;
}

/// ─────────────────────────────────────────────────────────────────────────
/// TYPOGRAPHY — numeric-first hierarchy for telemetry-heavy screens
/// ─────────────────────────────────────────────────────────────────────────
class AppText {
  // Subtle drop shadow behind text in dark mode only — with cards now more
  // transparent, text sits over a variable background (ambient glow blobs,
  // content behind the blur) instead of a flat fill, so a soft shadow keeps
  // it legible everywhere rather than just on the plainest patches.
  static List<Shadow>? _shadow(BuildContext c) =>
    Theme.of(c).brightness == Brightness.dark
      ? [Shadow(color: Colors.black.withOpacity(0.45), blurRadius: 6)]
      : null;

  static TextStyle numberXl(BuildContext c) => TextStyle(
    fontSize: 40, fontWeight: FontWeight.w800, height: 1.0,
    letterSpacing: -0.5, color: AppColors.text1Of(c), fontFamily: 'Inter', shadows: _shadow(c),
  );
  static TextStyle numberLg(BuildContext c) => TextStyle(
    fontSize: 28, fontWeight: FontWeight.w800, height: 1.05,
    letterSpacing: -0.3, color: AppColors.text1Of(c), fontFamily: 'Inter', shadows: _shadow(c),
  );
  static TextStyle heading(BuildContext c) => TextStyle(
    fontSize: 20, fontWeight: FontWeight.w700, color: AppColors.text1Of(c), fontFamily: 'Inter', shadows: _shadow(c),
  );
  static TextStyle subheading(BuildContext c) => TextStyle(
    fontSize: 16, fontWeight: FontWeight.w600, color: AppColors.text1Of(c), fontFamily: 'Inter', shadows: _shadow(c),
  );
  static TextStyle body(BuildContext c) => TextStyle(
    fontSize: 14, fontWeight: FontWeight.w500, color: AppColors.text2Of(c), fontFamily: 'Inter', shadows: _shadow(c),
  );
  static TextStyle label(BuildContext c) => TextStyle(
    fontSize: 11, fontWeight: FontWeight.w700, letterSpacing: 1.1,
    color: AppColors.text3Of(c), fontFamily: 'Inter', shadows: _shadow(c),
  );
}

/// ─────────────────────────────────────────────────────────────────────────
/// GRADIENTS — ambient blue glow, hero surfaces
/// ─────────────────────────────────────────────────────────────────────────
class AppGradients {
  static const heroBlue = LinearGradient(
    begin: Alignment.topLeft, end: Alignment.bottomRight,
    colors: [AppColors.electricBlue, Color(0xFF0F4FD1)],
  );

  static RadialGradient ambientGlow({double opacity = 0.28}) => RadialGradient(
    colors: [AppColors.electricBlue.withOpacity(opacity), Colors.transparent],
    radius: 0.9,
  );

  static RadialGradient ambientCyan({double opacity = 0.20}) => RadialGradient(
    colors: [AppColors.cyan.withOpacity(opacity), Colors.transparent],
    radius: 0.9,
  );
}

/// ─────────────────────────────────────────────────────────────────────────
/// THEME
/// ─────────────────────────────────────────────────────────────────────────
class AppTheme {
  static ThemeData get theme => ThemeData(
    useMaterial3: true,
    fontFamily: 'Inter',
    colorScheme: ColorScheme.fromSeed(
      seedColor: AppColors.primary,
      brightness: Brightness.light,
      surface: AppColors.surface,
    ),
    scaffoldBackgroundColor: AppColors.background,
    // Android TV: the D-pad moves focus between buttons, and Flutter paints
    // that focus with `focusColor`. Without an explicit value the highlight is
    // nearly invisible against these surfaces, leaving the user with no idea
    // what OK will activate. Harmless on phones — it only renders when
    // something genuinely holds focus (keyboard nav, Bluetooth mouse).
    focusColor: AppColors.electricBlue.withOpacity(0.22),
    hoverColor: AppColors.electricBlue.withOpacity(0.06),
    appBarTheme: const AppBarTheme(
      backgroundColor: Colors.transparent,
      foregroundColor: AppColors.text1,
      elevation: 0,
      scrolledUnderElevation: 0,
      centerTitle: false,
      titleTextStyle: TextStyle(
        fontSize: 20, fontWeight: FontWeight.w800,
        color: AppColors.text1, fontFamily: 'Inter',
      ),
      // Icon contrast only. The bar *colour* fields of
      // SystemUiOverlayStyle.dark/.light are dropped on purpose: they map to
      // Window.setStatusBarColor / setNavigationBarColor, which are deprecated
      // and no-ops under edge-to-edge on Android 15+. With a transparent bar
      // the icons must contrast with the app background, so the navigation-bar
      // icons flip to dark here (the old style assumed an opaque black bar).
      systemOverlayStyle: const SystemUiOverlayStyle(
        statusBarIconBrightness: Brightness.dark,
        statusBarBrightness: Brightness.light,
        systemNavigationBarIconBrightness: Brightness.dark,
      ),
    ),
    cardTheme: CardThemeData(
      color: AppColors.card,
      elevation: 0,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppRadius.card)),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: AppColors.surface.withOpacity(0.6),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(AppRadius.small),
        borderSide: BorderSide(color: AppColors.divider),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(AppRadius.small),
        borderSide: const BorderSide(color: AppColors.primary, width: 1.5),
      ),
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
    ),
    elevatedButtonTheme: ElevatedButtonThemeData(
      style: ElevatedButton.styleFrom(
        backgroundColor: AppColors.primary,
        foregroundColor: Colors.white,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppRadius.small)),
        padding: const EdgeInsets.symmetric(vertical: 16),
        textStyle: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700, fontFamily: 'Inter'),
        elevation: 0,
      ),
    ),
    pageTransitionsTheme: const PageTransitionsTheme(builders: {
      TargetPlatform.android: CupertinoPageTransitionsBuilder(),
      TargetPlatform.iOS:     CupertinoPageTransitionsBuilder(),
    }),
  );

  static ThemeData get darkTheme => ThemeData(
    useMaterial3: true,
    fontFamily: 'Inter',
    brightness: Brightness.dark,
    colorScheme: ColorScheme.fromSeed(
      seedColor: AppColors.primary,
      brightness: Brightness.dark,
      surface: AppColors.surfaceDark,
    ),
    scaffoldBackgroundColor: AppColors.backgroundDark,
    // See the light theme above — same reason, applied to the dark surfaces.
    focusColor: AppColors.electricBlue.withOpacity(0.30),
    hoverColor: AppColors.electricBlue.withOpacity(0.08),
    appBarTheme: const AppBarTheme(
      backgroundColor: Colors.transparent,
      foregroundColor: AppColors.text1Dark,
      elevation: 0,
      scrolledUnderElevation: 0,
      centerTitle: false,
      titleTextStyle: TextStyle(
        fontSize: 20, fontWeight: FontWeight.w800,
        color: AppColors.text1Dark, fontFamily: 'Inter',
      ),
      // Icon contrast only — the bar colour fields are omitted for the reason
      // documented in the light theme above. Light icons on dark content.
      systemOverlayStyle: const SystemUiOverlayStyle(
        statusBarIconBrightness: Brightness.light,
        statusBarBrightness: Brightness.dark,
        systemNavigationBarIconBrightness: Brightness.light,
      ),
    ),
    cardTheme: CardThemeData(
      color: AppColors.cardDark,
      elevation: 0,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppRadius.card)),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: AppColors.cardDark.withOpacity(0.6),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(AppRadius.small),
        borderSide: BorderSide(color: AppColors.dividerDark),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(AppRadius.small),
        borderSide: const BorderSide(color: AppColors.electricBlue, width: 1.5),
      ),
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
    ),
    elevatedButtonTheme: ElevatedButtonThemeData(
      style: ElevatedButton.styleFrom(
        backgroundColor: AppColors.electricBlue,
        foregroundColor: Colors.white,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppRadius.small)),
        padding: const EdgeInsets.symmetric(vertical: 16),
        textStyle: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700, fontFamily: 'Inter'),
        elevation: 0,
      ),
    ),
    pageTransitionsTheme: const PageTransitionsTheme(builders: {
      TargetPlatform.android: CupertinoPageTransitionsBuilder(),
      TargetPlatform.iOS:     CupertinoPageTransitionsBuilder(),
    }),
  );
}

// ── Formatters ──────────────────────────────────────────────────────────────
String fmtDateTime(DateTime? dt) {
  if (dt == null) return '—';
  final l = dt.toLocal();
  final d  = l.day.toString().padLeft(2,'0');
  final mo = l.month.toString().padLeft(2,'0');
  final h  = l.hour % 12 == 0 ? 12 : l.hour % 12;
  final mi = l.minute.toString().padLeft(2,'0');
  final s  = l.second.toString().padLeft(2,'0');
  final ap = l.hour >= 12 ? 'PM' : 'AM';
  return '${l.year}/$mo/$d ${h.toString().padLeft(2,'0')}:$mi:$s $ap';
}

String fmtDateShort(DateTime? dt) {
  if (dt == null) return '—';
  final l = dt.toLocal();
  const months = ['Jan','Feb','Mar','Apr','May','Jun','Jul','Aug','Sep','Oct','Nov','Dec'];
  return '${l.day} ${months[l.month-1]} ${l.year}';
}

String fmtTimeOnly(DateTime? dt) {
  if (dt == null) return '—';
  final l = dt.toLocal();
  final h  = l.hour % 12 == 0 ? 12 : l.hour % 12;
  final mi = l.minute.toString().padLeft(2,'0');
  final s  = l.second.toString().padLeft(2,'0');
  final ap = l.hour >= 12 ? 'PM' : 'AM';
  return '${h.toString().padLeft(2,'0')}:$mi:$s $ap';
}

String timeAgo(DateTime? dt) {
  if (dt == null) return '—';
  final diff = DateTime.now().difference(dt);
  if (diff.inSeconds < 60)  return '${diff.inSeconds}s ago';
  if (diff.inMinutes < 60)  return '${diff.inMinutes} min ago';
  if (diff.inHours < 24)    return '${diff.inHours}h ago';
  return '${diff.inDays}d ago';
}

String stoppedFor(DateTime? dt) {
  if (dt == null) return '';
  final diff = DateTime.now().difference(dt);
  final h = diff.inHours;
  final m = diff.inMinutes % 60;
  final s = diff.inSeconds % 60;
  if (h > 0) return '${h}h ${m}m';
  if (m > 0) return '${m}m ${s}s';
  return '${s}s';
}

String fmtDuration(int ms) {
  final s   = ms ~/ 1000;
  final h   = s ~/ 3600;
  final min = (s % 3600) ~/ 60;
  final sec = s % 60;
  if (h > 0)   return '${h}h ${min}m ${sec}s';
  if (min > 0) return '${min}m ${sec}s';
  return '${sec}s';
}

String fmtKm(double meters) => '${(meters / 1000).toStringAsFixed(1)} km';

Map<String, dynamic> eventMeta(String type) {
  const map = {
    'deviceOverspeed':  {'icon': Icons.speed,                  'color': 0xFFFFB020, 'bg': 0xFFFFF3DC, 'label': 'Overspeed'},
    'geofenceEnter':    {'icon': Icons.location_on,            'color': 0xFF8B5CF6, 'bg': 0xFFF1EBFF, 'label': 'Zone Entry'},
    'geofenceExit':     {'icon': Icons.logout,                 'color': 0xFF8B5CF6, 'bg': 0xFFF1EBFF, 'label': 'Zone Exit'},
    'ignitionOn':       {'icon': Icons.vpn_key_rounded,        'color': 0xFF18D889, 'bg': 0xFFDCFCEE, 'label': 'Engine ON'},
    'ignitionOff':      {'icon': Icons.vpn_key_off_rounded,    'color': 0xFF64748B, 'bg': 0xFFF1F5F9, 'label': 'Engine OFF'},
    'deviceOnline':     {'icon': Icons.wifi,                   'color': 0xFF18D889, 'bg': 0xFFDCFCEE, 'label': 'Online'},
    'deviceOffline':    {'icon': Icons.wifi_off,               'color': 0xFFFF4D67, 'bg': 0xFFFFE1E6, 'label': 'Offline'},
    'alarm':            {'icon': Icons.warning_amber_rounded,  'color': 0xFFFF4D67, 'bg': 0xFFFFE1E6, 'label': 'Alarm'},
    'deviceStopped':    {'icon': Icons.stop_circle_outlined,   'color': 0xFFFF4D67, 'bg': 0xFFFFE1E6, 'label': 'Vehicle Stopped'},
    'deviceMoving':     {'icon': Icons.directions_car_rounded, 'color': 0xFF1769FF, 'bg': 0xFFE3ECFF, 'label': 'Vehicle Moving'},
    'deviceInactive':   {'icon': Icons.bedtime_rounded,        'color': 0xFF64748B, 'bg': 0xFFF1F5F9, 'label': 'Inactive'},
    'hardBraking':      {'icon': Icons.pan_tool_rounded,       'color': 0xFFFF4D67, 'bg': 0xFFFFE1E6, 'label': 'Hard Braking'},
    'hardAcceleration': {'icon': Icons.flash_on_rounded,       'color': 0xFFFFB020, 'bg': 0xFFFFF3DC, 'label': 'Hard Acceleration'},
    'hardCornering':    {'icon': Icons.rotate_right_rounded,   'color': 0xFFFFB020, 'bg': 0xFFFFF3DC, 'label': 'Hard Cornering'},
    'lowBattery':       {'icon': Icons.battery_alert_rounded,  'color': 0xFFFF4D67, 'bg': 0xFFFFE1E6, 'label': 'Low Battery'},
    'powerCut':         {'icon': Icons.power_off_rounded,      'color': 0xFFFF4D67, 'bg': 0xFFFFE1E6, 'label': 'Power Cut'},
    // ── Engine-emitted types the original 16-key set omitted ──
    'maintenance':        {'icon': Icons.build_rounded,          'color': 0xFFFFB020, 'bg': 0xFFFFF3DC, 'label': 'Maintenance Due'},
    'powerTamper':        {'icon': Icons.shield_rounded,         'color': 0xFFFF4D67, 'bg': 0xFFFFE1E6, 'label': 'Power Tamper'},
    'idleStart':          {'icon': Icons.pause_circle_outline,   'color': 0xFFFFB020, 'bg': 0xFFFFF3DC, 'label': 'Idle Start'},
    'idleEnd':            {'icon': Icons.play_circle_outline,    'color': 0xFF18D889, 'bg': 0xFFDCFCEE, 'label': 'Idle End'},
    'excessIdleStart':    {'icon': Icons.hourglass_bottom,       'color': 0xFFFF4D67, 'bg': 0xFFFFE1E6, 'label': 'Excess Idle Start'},
    'excessIdleEnd':      {'icon': Icons.hourglass_top,          'color': 0xFF18D889, 'bg': 0xFFDCFCEE, 'label': 'Excess Idle End'},
    'weakSignal':         {'icon': Icons.signal_cellular_alt_1_bar_rounded, 'color': 0xFFFFB020, 'bg': 0xFFFFF3DC, 'label': 'Weak Signal'},
    'lowExternalVoltage': {'icon': Icons.battery_charging_full_rounded,     'color': 0xFFFF4D67, 'bg': 0xFFFFE1E6, 'label': 'Low External Voltage'},
    'tripStart':          {'icon': Icons.play_arrow_rounded,     'color': 0xFF1769FF, 'bg': 0xFFE3ECFF, 'label': 'Trip Start'},
    'tripEnd':            {'icon': Icons.stop_rounded,           'color': 0xFF64748B, 'bg': 0xFFF1F5F9, 'label': 'Trip End'},
  };
  return map[type] ?? {'icon': Icons.notifications_rounded, 'color': 0xFFFFB020, 'bg': 0xFFFFF3DC, 'label': type};
}
