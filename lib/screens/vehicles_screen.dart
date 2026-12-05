// lib/screens/vehicles_screen.dart — v4 (glassmorphism)
// Search bar, filter pills, glass vehicle cards with plate/model/status/sensors
// Tapping opens VehicleDetailScreen with tabs: Dashboard|Trips|Alerts|Reports|Sensor|Commands
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../services/app_state.dart';
import '../models/api_models.dart';
import '../utils/theme.dart';
import '../utils/external_maps.dart';
import '../utils/tv.dart';
import '../widgets/glass_widgets.dart';
import 'vehicle_detail_screen.dart';

class VehiclesScreen extends StatefulWidget {
  final DeviceStatus? initialFilter;
  final bool showBackButton;
  const VehiclesScreen({super.key, this.initialFilter, this.showBackButton = false});
  @override
  State<VehiclesScreen> createState() => _VehiclesScreenState();
}

class _VehiclesScreenState extends State<VehiclesScreen> with AutomaticKeepAliveClientMixin {
  @override bool get wantKeepAlive => true;

  final _searchCtrl = TextEditingController();
  String _query = '';
  DeviceStatus? _filter;

  @override
  void initState() {
    super.initState();
    _filter = widget.initialFilter;
  }

  @override
  void dispose() { _searchCtrl.dispose(); super.dispose(); }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final state = context.watch<AppState>();
    final filtered = state.devices.where((d) {
      if (_filter != null && state.statusFor(d) != _filter) return false;
      if (_query.isNotEmpty && !d.name.toLowerCase().contains(_query.toLowerCase()) &&
          !d.uniqueId.contains(_query)) return false;
      return true;
    }).toList();

    return AmbientBackground(
      child: Scaffold(
        backgroundColor: Colors.transparent,
        body: SafeArea(child: Column(children: [
          // Header
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 0),
            child: Column(children: [
              Align(alignment: Alignment.centerLeft, child: Row(mainAxisSize: MainAxisSize.min, children: [
                if (widget.showBackButton) ...[
                  TvFocusable(
                    ringRadius: 20,
                    onActivate: () => Navigator.pop(context),
                    child: Container(width: 36, height: 36,
                      decoration: BoxDecoration(color: AppColors.text4Of(context).withOpacity(0.12), shape: BoxShape.circle),
                      child: Icon(Icons.arrow_back_rounded, size: 18, color: AppColors.text1Of(context))),
                  ),
                  const SizedBox(width: 12),
                ],
                Text('Vehicles', style: AppText.numberLg(context)),
                const Spacer(),
                // Pull-to-refresh is unreachable with a D-pad, so TV gets an
                // explicit control (it renders as zero-width elsewhere).
                if (state.isLoading)
                  const Padding(
                    padding: EdgeInsets.only(right: 8),
                    child: SizedBox(
                      width: 18, height: 18,
                      child: CircularProgressIndicator(
                          strokeWidth: 2, color: AppColors.electricBlue),
                    ),
                  )
                else
                  TvRefreshButton(onRefresh: state.refresh),
              ])),
              const SizedBox(height: 12),
              // Search bar
              GlassCard(
                level: GlassLevel.nav,
                radius: AppRadius.small,
                padding: EdgeInsets.zero,
                child: TvTextField(
                  controller: _searchCtrl,
                  onChanged: (v) => setState(() => _query = v),
                  style: TextStyle(color: AppColors.text1Of(context)),
                  decoration: InputDecoration(
                    hintText: 'Search by plate number...',
                    hintStyle: TextStyle(color: AppColors.text4Of(context)),
                    prefixIcon: Icon(Icons.search_rounded, color: AppColors.text4Of(context), size: 20),
                    suffixIcon: _query.isNotEmpty ? IconButton(
                      icon: Icon(Icons.close_rounded, size: 18, color: AppColors.text4Of(context)),
                      onPressed: () { _searchCtrl.clear(); setState(() => _query = ''); },
                    ) : null,
                    border: InputBorder.none,
                    contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
                  ),
                ),
              ),
              const SizedBox(height: 10),
              // Filter pills
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(children: [
                  _pill(context, 'All', null, state),
                  _pill(context, 'Moving',   DeviceStatus.running, state),
                  _pill(context, 'Stopped',  DeviceStatus.stopped, state),
                  _pill(context, 'Idle',     DeviceStatus.idle,    state),
                  _pill(context, 'Inactive', DeviceStatus.offline, state),
                ]),
              ),
              const SizedBox(height: 10),
            ]),
          ),

          // List
          Expanded(child: state.isLoading && state.devices.isEmpty
            ? const Center(child: CircularProgressIndicator(color: AppColors.electricBlue, strokeWidth: 2))
            : filtered.isEmpty
              ? Center(child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                  Icon(Icons.directions_car_outlined, size: 56, color: AppColors.text4Of(context)),
                  const SizedBox(height: 12),
                  Text('No vehicles found', style: AppText.body(context)),
                ]))
              : RefreshIndicator(
                  onRefresh: state.refresh,
                  color: AppColors.electricBlue,
                  backgroundColor: AppColors.cardOf(context),
                  child: ListView.builder(
                    padding: const EdgeInsets.fromLTRB(16, 10, 16, 24),
                    itemCount: filtered.length,
                    itemBuilder: (ctx, i) {
                      final d = filtered[i];
                      final p = state.posFor(d.id);
                      final s = state.statusFor(d);
                      return _VehicleCard(
                        device: d, pos: p, status: s,
                        onTap: () => Navigator.push(ctx, MaterialPageRoute(
                          builder: (_) => VehicleDetailScreen(device: d))),
                      );
                    },
                  ),
                ),
          ),
        ])),
      ),
    );
  }

  Widget _pill(BuildContext context, String label, DeviceStatus? status, AppState state) {
    final selected = _filter == status;
    final col = status != null ? AppColors.forStatus(status) : AppColors.electricBlue;
    final count = status == null ? state.devices.length
        : state.statusCounts[status] ?? 0;
    return TvFocusable(
      ringRadius: AppRadius.pill,
      onActivate: () => setState(() => _filter = status),
      child: AnimatedContainer(
        duration: AppMotion.fast,
        margin: const EdgeInsets.only(right: 8, bottom: 2),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
        decoration: BoxDecoration(
          color: selected ? col.withOpacity(0.14) : AppColors.cardOf(context).withOpacity(0.5),
          borderRadius: BorderRadius.circular(AppRadius.pill),
          border: selected ? Border.all(color: col, width: 1.5) : Border.all(color: AppColors.dividerOf(context)),
        ),
        child: Text('$label ($count)', style: TextStyle(
          fontSize: 12, fontWeight: FontWeight.w600,
          color: selected ? col : AppColors.text3Of(context))),
      ),
    );
  }
}

// ── Vehicle card ──────────────────────────────────────────────────────────
class _VehicleCard extends StatelessWidget {
  final Device device;
  final Position? pos;
  final DeviceStatus status;
  final VoidCallback onTap;
  const _VehicleCard({required this.device, required this.pos, required this.status, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final col  = AppColors.forStatus(status);
    final spd  = pos?.speedKmh.round() ?? 0;
    final ignOn = pos?.ignition == true;
    final blocked = pos?.blocked == true;
    final hasLoc = pos != null;

    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: GlassCard(
        padding: EdgeInsets.zero,
        onTap: onTap,
        glowColor: status == DeviceStatus.running ? col : null,
        glowOpacity: 0.14,
        child: Column(children: [
          // Top row
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 10),
            child: Row(children: [
              // Car icon
              Container(
                width: 48, height: 48,
                decoration: BoxDecoration(color: col.withOpacity(0.14), shape: BoxShape.circle),
                child: Icon(Icons.directions_car_rounded, color: col, size: 26)),
              const SizedBox(width: 12),
              Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(device.name, style: AppText.subheading(context).copyWith(fontSize: 16)),
                Text(device.model ?? device.uniqueId, style: AppText.body(context).copyWith(fontSize: 12)),
              ])),
              // Status badge
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
                decoration: BoxDecoration(color: col.withOpacity(0.14), borderRadius: BorderRadius.circular(AppRadius.pill)),
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  GlowDot(color: col, size: 6),
                  const SizedBox(width: 2),
                  Text(statusLabel(status).toUpperCase(),
                    style: TextStyle(fontSize: 10, fontWeight: FontWeight.w800, color: col, letterSpacing: 0.5)),
                ]),
              ),
            ]),
          ),

          // Location strip
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 0),
            child: TvFocusable(
              ringRadius: 12,
              enabled: hasLoc,
              onActivate: hasLoc
                  ? () => openInGoogleMaps(context, pos!.latitude, pos!.longitude, label: device.name)
                  : null,
              child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              decoration: BoxDecoration(
                color: hasLoc && pos!.address != null
                  ? AppColors.electricBlue.withOpacity(0.08)
                  : AppColors.text4Of(context).withOpacity(0.06),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Row(children: [
                Icon(Icons.location_on_rounded, size: 16,
                  color: hasLoc ? AppColors.electricBlue : AppColors.text4Of(context)),
                const SizedBox(width: 8),
                Expanded(child: Text(
                  hasLoc
                    ? (pos!.address ?? '${pos!.latitude.toStringAsFixed(5)}, ${pos!.longitude.toStringAsFixed(5)}')
                    : 'Location unavailable\nLast active: Never',
                  style: TextStyle(
                    fontSize: 12, fontWeight: FontWeight.w500,
                    color: hasLoc ? AppColors.electricBlue : AppColors.text3Of(context)),
                  maxLines: 2, overflow: TextOverflow.ellipsis)),
                if (hasLoc) const Icon(Icons.open_in_new_rounded, size: 14, color: AppColors.electricBlue),
              ]),
              ),
            ),
          ),

          // Sensor row
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 14),
            child: Row(children: [
              _SensorPill(Icons.speed_rounded,            '$spd km/h'),
              const SizedBox(width: 12),
              _SensorPill(Icons.vpn_key_rounded,          ignOn ? 'ON' : 'OFF',    color: ignOn ? AppColors.successGreen : null),
              const SizedBox(width: 12),
              _SensorPill(blocked ? Icons.lock_rounded : Icons.lock_open_rounded,
                blocked ? 'LOCKED' : 'OPEN',
                color: blocked ? AppColors.criticalRed : null),
              const Spacer(),
              if (pos?.serverTime != null)
                Row(children: [
                  Icon(Icons.access_time_rounded, size: 13, color: AppColors.text4Of(context)),
                  const SizedBox(width: 4),
                  Text(fmtTimeOnly(pos!.serverTime),
                    style: TextStyle(fontSize: 11, color: AppColors.text4Of(context))),
                ]),
            ]),
          ),
        ]),
      ),
    );
  }
}

class _SensorPill extends StatelessWidget {
  final IconData icon;
  final String label;
  final Color? color;
  const _SensorPill(this.icon, this.label, {this.color});
  @override
  Widget build(BuildContext context) => Row(mainAxisSize: MainAxisSize.min, children: [
    Icon(icon, size: 14, color: color ?? AppColors.text4Of(context)),
    const SizedBox(width: 4),
    Text(label, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: color ?? AppColors.text3Of(context))),
  ]);
}
