// lib/screens/dashboard_screen.dart — v6 (Interactive Glassmorphism + Live Telemetry)
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../services/app_state.dart';
import '../models/api_models.dart';
import '../utils/theme.dart';
import '../utils/tv.dart';
import '../widgets/glass_widgets.dart';
import 'vehicles_screen.dart';

class DashboardScreen extends StatelessWidget {
  final VoidCallback? onSeeAllAlerts;
  final VoidCallback? onSeeMap;
  const DashboardScreen({super.key, this.onSeeAllAlerts, this.onSeeMap});

  @override
  Widget build(BuildContext context) {
    final state  = context.watch<AppState>();
    final sess   = state.session;
    final counts = state.statusCounts;
    final total  = state.devices.length;
    final moving = counts[DeviceStatus.running] ?? 0;
    final idle   = counts[DeviceStatus.idle]    ?? 0;
    final stopped= counts[DeviceStatus.stopped] ?? 0;
    final inactive= (counts[DeviceStatus.offline] ?? 0) + (counts[DeviceStatus.nodata] ?? 0);
    final live = total - inactive;
    final overspeed = state.events.where((e) => e.type == 'deviceOverspeed').length;
    final criticalAlerts = state.criticalEventCount;
    final totalAlerts = state.events.length;

    // Day name
    final now = DateTime.now();
    const days = ['Monday','Tuesday','Wednesday','Thursday','Friday','Saturday','Sunday'];
    const months = ['Jan','Feb','Mar','Apr','May','Jun','Jul','Aug','Sep','Oct','Nov','Dec'];
    final dayStr = '${days[now.weekday-1]}, ${months[now.month-1]} ${now.day}';

    void goToVehicles(DeviceStatus? filter) {
      Navigator.push(context, MaterialPageRoute(
        builder: (_) => VehiclesScreen(initialFilter: filter, showBackButton: true)));
    }

    return AmbientBackground(
      child: RefreshIndicator(
        onRefresh: state.refresh,
        color: AppColors.electricBlue,
        backgroundColor: AppColors.cardOf(context),
        child: CustomScrollView(slivers: [
          // ── Header ──
          SliverToBoxAdapter(child: Padding(
            padding: EdgeInsets.only(
              top: MediaQuery.of(context).padding.top + 12,
              left: 20, right: 20, bottom: 4),
            child: Row(children: [
              Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [
                  Text(dayStr, style: AppText.label(context)),
                  const SizedBox(width: 8),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                    decoration: BoxDecoration(
                      color: (state.wsConnected ? AppColors.successGreen : AppColors.warningAmber).withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(AppRadius.pill),
                      border: Border.all(
                        color: (state.wsConnected ? AppColors.successGreen : AppColors.warningAmber).withValues(alpha: 0.3),
                      ),
                    ),
                    child: Row(mainAxisSize: MainAxisSize.min, children: [
                      GlowDot(
                        color: state.wsConnected ? AppColors.successGreen : AppColors.warningAmber,
                        size: 5,
                      ),
                      const SizedBox(width: 5),
                      Text(
                        state.wsConnected ? 'LIVE' : 'POLLING',
                        style: TextStyle(
                          fontSize: 9,
                          fontWeight: FontWeight.w800,
                          letterSpacing: 0.5,
                          color: state.wsConnected ? AppColors.successGreen : AppColors.warningAmber,
                        ),
                      ),
                    ]),
                  ),
                ]),
                const SizedBox(height: 4),
                Text('Hello, ${sess?.name ?? "Admin"}', style: AppText.numberLg(context)),
              ])),
              TvRefreshButton(onRefresh: state.refresh),
            ]),
          )),

          // ── Fleet size hero card ──
          SliverToBoxAdapter(child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 18, 16, 0),
            child: GlassCard(
              level: GlassLevel.card,
              radius: AppRadius.cardLg,
              glowColor: AppColors.electricBlue,
              glowOpacity: 0.22,
              padding: const EdgeInsets.fromLTRB(22, 20, 22, 20),
              child: Row(crossAxisAlignment: CrossAxisAlignment.center, children: [
                Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('TOTAL FLEET', style: AppText.label(context).copyWith(color: AppColors.electricBlue)),
                  const SizedBox(height: 6),
                  Text('$total', style: AppText.numberXl(context)),
                  const SizedBox(height: 12),
                  Row(children: [
                    const GlowDot(color: AppColors.successGreen, size: 7),
                    const SizedBox(width: 8),
                    Text('$live Connected', style: AppText.body(context).copyWith(fontWeight: FontWeight.w700)),
                    const SizedBox(width: 16),
                    Container(width: 5, height: 5, decoration: BoxDecoration(
                      color: AppColors.text4Of(context), shape: BoxShape.circle)),
                    const SizedBox(width: 16),
                    Text('$inactive Offline', style: AppText.body(context)),
                  ]),
                ])),
                if (total > 0) ...[
                  const SizedBox(width: 12),
                  GestureDetector(
                    onTap: () => goToVehicles(null),
                    child: _FleetDonut(
                      moving: moving, idle: idle, stopped: stopped, inactive: inactive,
                      size: 88,
                    ),
                  ),
                ],
              ]),
            ),
          )),

          // ── Live Status ──
          _SectionHeader(title: 'Live Status', actionLabel: 'See Map', onAction: onSeeMap),

          SliverToBoxAdapter(child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: GridView.count(
              crossAxisCount: 2,
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              crossAxisSpacing: 12,
              mainAxisSpacing: 12,
              childAspectRatio: 1.9,
              children: [
                _StatusCard(count: moving,   label: 'Moving',   icon: Icons.navigation_rounded,          color: AppColors.electricBlue,
                  onTap: () => goToVehicles(DeviceStatus.running)),
                _StatusCard(count: idle,     label: 'Idle',     icon: Icons.hourglass_empty_rounded,     color: AppColors.warningAmber,
                  onTap: () => goToVehicles(DeviceStatus.idle)),
                _StatusCard(count: stopped,  label: 'Stopped',  icon: Icons.stop_circle_rounded,         color: AppColors.criticalRed,
                  onTap: () => goToVehicles(DeviceStatus.stopped)),
                _StatusCard(count: inactive, label: 'Inactive', icon: Icons.power_settings_new_rounded,  color: AppColors.offline,
                  onTap: () => goToVehicles(DeviceStatus.offline)),
              ],
            ),
          )),

          // ── Today's Activity ──
          const SliverToBoxAdapter(child: SizedBox(height: 8)),
          _SectionHeader(title: "Fleet Activity", actionLabel: 'See Alerts', onAction: onSeeAllAlerts),

          SliverToBoxAdapter(child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: GlassCard(
              level: GlassLevel.card,
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 16),
              child: Row(children: [
                Expanded(child: _ActivityStat(label: 'Total Alerts', value: '$totalAlerts', color: AppColors.text1Of(context))),
                Container(width: 1, height: 40, color: AppColors.dividerOf(context)),
                Expanded(child: _ActivityStat(label: 'Overspeed', value: '$overspeed', color: AppColors.criticalRed)),
                Container(width: 1, height: 40, color: AppColors.dividerOf(context)),
                Expanded(child: _ActivityStat(label: 'Critical', value: '$criticalAlerts', color: criticalAlerts > 0 ? AppColors.criticalRed : AppColors.successGreen)),
              ]),
            ),
          )),

          // ── Recent Alerts ──
          _SectionHeader(title: 'Recent Alerts', actionLabel: 'See All', onAction: onSeeAllAlerts),

          SliverList(delegate: SliverChildBuilderDelegate((ctx, i) {
            if (i >= state.events.take(5).length) return null;
            final e = state.events[i];
            final dev = state.devices.firstWhere((d) => d.id == e.deviceId,
              orElse: () => Device(id: 0, name: 'Unknown', uniqueId: '', status: '', attributes: {}));
            final meta = eventMeta(e.type);
            final col  = Color(meta['color'] as int);
            const criticalTypes = {'deviceOverspeed', 'alarm', 'hardBraking', 'deviceOffline', 'powerCut', 'lowBattery'};
            final isCritical = criticalTypes.contains(e.type);
            return Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: GlassCard(
                level: GlassLevel.card,
                padding: const EdgeInsets.all(14),
                glowColor: isCritical ? col : null,
                glowOpacity: 0.16,
                child: Row(children: [
                  Container(width: 40, height: 40,
                    decoration: BoxDecoration(color: col.withValues(alpha: 0.14), borderRadius: BorderRadius.circular(12)),
                    child: Icon(meta['icon'] as IconData, color: col, size: 20)),
                  const SizedBox(width: 12),
                  Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(meta['label'] as String, style: AppText.subheading(context).copyWith(fontSize: 13)),
                    Text(dev.name, style: AppText.body(context).copyWith(fontSize: 12)),
                  ])),
                  Text(timeAgo(e.serverTime ?? e.eventTime), style: AppText.label(context).copyWith(letterSpacing: 0)),
                ]),
              ),
            );
          }, childCount: state.events.take(5).length)),

          const SliverToBoxAdapter(child: SizedBox(height: 90)),
        ]),
      ),
    );
  }
}

class _SectionHeader extends StatelessWidget {
  final String title;
  final String actionLabel;
  final VoidCallback? onAction;
  const _SectionHeader({required this.title, required this.actionLabel, this.onAction});

  @override
  Widget build(BuildContext context) => SliverToBoxAdapter(child: Padding(
    padding: const EdgeInsets.fromLTRB(20, 22, 20, 10),
    child: Row(children: [
      Text(title, style: AppText.heading(context)),
      const Spacer(),
      TvFocusable(
        ringRadius: AppRadius.pill,
        onActivate: onAction,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 4),
          child: Text(actionLabel,
            style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: AppColors.electricBlue)),
        ),
      ),
    ]),
  ));
}

class _StatusCard extends StatelessWidget {
  final int count;
  final String label;
  final IconData icon;
  final Color color;
  final VoidCallback? onTap;
  const _StatusCard({required this.count, required this.label, required this.icon, required this.color, this.onTap});

  @override
  Widget build(BuildContext context) => GlassCard(
    padding: const EdgeInsets.symmetric(horizontal: 14),
    onTap: onTap,
    child: Row(children: [
      Container(width: 42, height: 42,
        decoration: BoxDecoration(color: color.withValues(alpha: 0.14), shape: BoxShape.circle),
        child: Icon(icon, color: color, size: 22)),
      const SizedBox(width: 12),
      Expanded(child: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('$count', style: AppText.numberLg(context).copyWith(color: color, fontSize: 24)),
        Text(label, style: AppText.body(context).copyWith(fontSize: 12)),
      ])),
      if (onTap != null) Icon(Icons.chevron_right_rounded, size: 18, color: AppColors.text4Of(context)),
    ]),
  );
}

class _ActivityStat extends StatelessWidget {
  final String label, value;
  final Color color;
  const _ActivityStat({required this.label, required this.value, required this.color});
  @override
  Widget build(BuildContext context) => Column(children: [
    Text(label, style: AppText.body(context).copyWith(fontSize: 12)),
    const SizedBox(height: 4),
    Text(value, style: AppText.numberLg(context).copyWith(color: color, fontSize: 22)),
  ]);
}

/// Donut chart showing the fleet's status breakdown at a glance
class _FleetDonut extends StatelessWidget {
  final int moving, idle, stopped, inactive;
  final double size;
  const _FleetDonut({required this.moving, required this.idle, required this.stopped, required this.inactive, required this.size});

  @override
  Widget build(BuildContext context) {
    final total = moving + idle + stopped + inactive;
    return SizedBox(
      width: size, height: size,
      child: CustomPaint(
        painter: _DonutPainter(
          segments: total == 0 ? [] : [
            _DonutSeg(moving / total,   AppColors.electricBlue),
            _DonutSeg(idle / total,     AppColors.warningAmber),
            _DonutSeg(stopped / total,  AppColors.criticalRed),
            _DonutSeg(inactive / total, AppColors.offline),
          ],
          trackColor: AppColors.text4Of(context).withValues(alpha: 0.14),
        ),
        child: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text('$total', style: TextStyle(
                fontSize: 18, fontWeight: FontWeight.w800, color: AppColors.text1Of(context))),
              Text('ALL', style: TextStyle(
                fontSize: 9, fontWeight: FontWeight.w700, color: AppColors.text4Of(context), letterSpacing: 0.6)),
            ],
          ),
        ),
      ),
    );
  }
}

class _DonutSeg {
  final double fraction;
  final Color color;
  _DonutSeg(this.fraction, this.color);
}

class _DonutPainter extends CustomPainter {
  final List<_DonutSeg> segments;
  final Color trackColor;
  _DonutPainter({required this.segments, required this.trackColor});

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final radius = (math.min(size.width, size.height) - 12) / 2;
    final rect = Rect.fromCircle(center: center, radius: radius);
    const strokeWidth = 9.0;

    canvas.drawArc(rect, 0, 2 * math.pi, false,
      Paint()..color = trackColor..style = PaintingStyle.stroke..strokeWidth = strokeWidth);

    double start = -math.pi / 2;
    for (final seg in segments) {
      if (seg.fraction <= 0) continue;
      final sweep = 2 * math.pi * seg.fraction;
      canvas.drawArc(rect, start, sweep - 0.04, false,
        Paint()
          ..color = seg.color
          ..style = PaintingStyle.stroke
          ..strokeWidth = strokeWidth
          ..strokeCap = StrokeCap.round);
      start += sweep;
    }
  }

  @override
  bool shouldRepaint(_DonutPainter oldDelegate) =>
      oldDelegate.segments != segments || oldDelegate.trackColor != trackColor;
}
