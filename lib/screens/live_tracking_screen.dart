// lib/screens/live_tracking_screen.dart  — v4 (glassmorphism)
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import '../services/app_state.dart';
import '../models/api_models.dart';
import '../utils/theme.dart';
import '../utils/external_maps.dart';
import '../utils/tv.dart';
import '../utils/map_dpad.dart';
import '../widgets/shared_widgets.dart';
import '../widgets/glass_widgets.dart';

class LiveTrackingScreen extends StatefulWidget {
  final Device device;
  const LiveTrackingScreen({super.key, required this.device});
  @override
  State<LiveTrackingScreen> createState() => _LiveTrackingScreenState();
}

class _LiveTrackingScreenState extends State<LiveTrackingScreen> {
  final _mapCtrl = MapController();
  bool _followVehicle = true;
  bool _showInfo = true;
  int _mapStyle = 0;   // 0=streets, 1=satellite, 2=dark
  final List<LatLng> _trail = [];
  Position? _lastPos;

  // FIX: manual 10s poll for this screen so it always has fresh data
  static const _tileUrls = [
    'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
    'https://server.arcgisonline.com/ArcGIS/rest/services/World_Imagery/MapServer/tile/{z}/{y}/{x}',
    'https://cartodb-basemaps-{s}.global.ssl.fastly.net/dark_all/{z}/{x}/{y}.png',
  ];
  static const _styleLabels = ['Streets', 'Satellite', 'Dark'];

  void _updateTrail(Position pos) {
    if (_lastPos == null || pos.id != _lastPos!.id) {
      final pt = LatLng(pos.latitude, pos.longitude);
      if (_trail.isEmpty || (_trail.last.latitude - pos.latitude).abs() > 0.00005
          || (_trail.last.longitude - pos.longitude).abs() > 0.00005) {
        _trail.add(pt);
        if (_trail.length > 200) _trail.removeAt(0);
      }
      _lastPos = pos;
    }
  }

  @override
  Widget build(BuildContext context) {
    final state  = context.watch<AppState>();
    final pos    = state.posFor(widget.device.id);
    final status = state.statusFor(widget.device);
    final col    = AppColors.forStatus(status);
    final spd    = pos?.speedKmh ?? 0.0;
    final center = pos != null ? LatLng(pos.latitude, pos.longitude) : const LatLng(31.5, 74.3);
    final dist   = (pos?.totalDistance ?? 0) / 1000;

    if (pos != null) _updateTrail(pos);

    if (_followVehicle && pos != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        try { _mapCtrl.move(center, _mapCtrl.camera.zoom); } catch (_) {}
      });
    }

    return Scaffold(
      backgroundColor: AppColors.bg(context),
      body: SafeArea(child: Column(children: [
        // ── Header ──
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
          child: GlassCard(
            level: GlassLevel.nav,
            radius: AppRadius.card,
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            child: Row(children: [
              _CircleBtn(icon: Icons.arrow_back_ios_new_rounded,
                onTap: () => Navigator.pop(context)),
              Expanded(child: Text('Live Tracking', textAlign: TextAlign.center,
                style: AppText.subheading(context).copyWith(fontSize: 18))),
              _CircleBtn(
                icon: _followVehicle ? Icons.navigation_rounded : Icons.navigation_outlined,
                color: _followVehicle ? AppColors.electricBlue : null,
                onTap: () => setState(() => _followVehicle = !_followVehicle)),
            ]),
          ),
        ),
        const SizedBox(height: 8),

        // ── Map ──
        Expanded(child: Stack(children: [
          // On TV the D-pad pans/zooms this map (arrows, +/-, PageUp/Down,
          // Home to snap back to the vehicle). It takes initial focus so the
          // remote is useful the moment the screen opens.
          TvMapDpad(
            controller: _mapCtrl,
            autofocus: TvPlatform.isTv,
            onSelect: () => setState(() => _followVehicle = !_followVehicle),
            onRecenter: () => _mapCtrl.move(center, 15),
            child: FlutterMap(
            mapController: _mapCtrl,
            options: MapOptions(
              initialCenter: center,
              initialZoom: 15,
              onTap: (_, __) => setState(() => _followVehicle = false),
            ),
            children: [
              TileLayer(
                urlTemplate: _tileUrls[_mapStyle],
                subdomains: const ['a', 'b', 'c', 'd'],
                userAgentPackageName: 'com.axiontrack.technology',
              ),
              // Trail polyline
              if (_trail.length >= 2) PolylineLayer<Object>(polylines: [
                Polyline(points: _trail, strokeWidth: 3,
                  color: col.withValues(alpha: 0.6)),
              ]),
              if (pos != null) MarkerLayer(markers: [
                Marker(
                  point: center, width: 52, height: 52,
                  child: Transform.rotate(
                    angle: pos.course * 3.14159 / 180,
                    child: Container(
                      decoration: BoxDecoration(
                        color: col.withValues(alpha: 0.15),
                        shape: BoxShape.circle,
                        boxShadow: [BoxShadow(color: col.withValues(alpha: 0.5), blurRadius: 16)],
                      ),
                      child: Icon(Icons.navigation_rounded, color: col, size: 32,
                        shadows: [Shadow(color: Colors.black.withValues(alpha: 0.3), blurRadius: 6)]),
                    ),
                  ),
                ),
              ]),
            ],
          ),
            ),

          // ── Top pill ──
          Positioned(top: 12, left: 12, right: 12,
            child: GlassCard(
              level: GlassLevel.nav,
              radius: AppRadius.card,
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
              child: Row(children: [
                Flexible(child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                  Text('VEHICLE', style: AppText.label(context)),
                  Text(widget.device.name, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: col),
                    maxLines: 1, overflow: TextOverflow.ellipsis),
                ])),
                const Spacer(),
                StatusBadge(status),
                const Spacer(),
                Flexible(child: Column(crossAxisAlignment: CrossAxisAlignment.end, mainAxisSize: MainAxisSize.min, children: [
                  Text('TOTAL DIST', style: AppText.label(context)),
                  Text('${dist.toStringAsFixed(2)} km', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: AppColors.text1Of(context)),
                    maxLines: 1, overflow: TextOverflow.ellipsis),
                ])),
              ]),
            ),
          ),

          // ── Map controls ──
          Positioned(right: 12, bottom: _showInfo ? 210 : 90, child: Column(children: [
            _MapBtn(icon: Icons.add,        onTap: () => _mapCtrl.move(_mapCtrl.camera.center, _mapCtrl.camera.zoom + 1)),
            const SizedBox(height: 8),
            _MapBtn(icon: Icons.remove,     onTap: () => _mapCtrl.move(_mapCtrl.camera.center, _mapCtrl.camera.zoom - 1)),
            const SizedBox(height: 8),
            _MapBtn(icon: Icons.layers_outlined, onTap: () => setState(() => _mapStyle = (_mapStyle + 1) % 3),
              label: _styleLabels[_mapStyle]),
            const SizedBox(height: 8),
            _MapBtn(icon: _showInfo ? Icons.expand_more_rounded : Icons.expand_less_rounded,
              onTap: () => setState(() => _showInfo = !_showInfo)),
            if (pos != null) ...[
              const SizedBox(height: 8),
              _MapBtn(icon: Icons.map_rounded,
                onTap: () => openInGoogleMaps(context, pos.latitude, pos.longitude, label: widget.device.name)),
            ],
          ])),

          // ── GPS coords pill ──
          if (pos != null) Positioned(bottom: _showInfo ? 160 : 40, left: 12,
            child: GlassCard(
              level: GlassLevel.nav,
              radius: AppRadius.small,
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              child: Text(
                '${pos.latitude.toStringAsFixed(5)}, ${pos.longitude.toStringAsFixed(5)}',
                style: TextStyle(fontSize: 10, fontWeight: FontWeight.w600, color: AppColors.text2Of(context), fontFamily: 'monospace'),
              ),
            ),
          ),
        ])),

        // ── Bottom info panel ──
        AnimatedContainer(
          duration: AppMotion.standard,
          curve: AppMotion.easeOut,
          height: _showInfo ? null : 0,
          child: _showInfo ? Padding(
            padding: const EdgeInsets.fromLTRB(12, 0, 12, 10),
            child: GlassCard(
              level: GlassLevel.sheet,
              radius: AppRadius.sheet,
              glowColor: col,
              glowOpacity: 0.12,
              padding: const EdgeInsets.fromLTRB(20, 14, 20, 20),
              child: Column(children: [
                Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    _InfoRow(Icons.link_rounded,          statusLabel(status), valueColor: col),
                    const SizedBox(height: 8),
                    _InfoRow(Icons.access_time_rounded,   fmtDateTime(pos?.serverTime ?? pos?.fixTime)),
                    const SizedBox(height: 8),
                    _InfoRow(Icons.explore_rounded,       pos != null ? '${pos.course.round()}° · ${pos.altitude.round()} m alt' : '—'),
                    const SizedBox(height: 8),
                    TvFocusable(
                      ringRadius: 8,
                      enabled: pos != null,
                      onActivate: pos != null
                          ? () => openInGoogleMaps(context, pos.latitude, pos.longitude, label: widget.device.name)
                          : null,
                      child: Row(children: [
                        Expanded(child: _InfoRow(Icons.location_on_outlined,
                          pos?.address ?? (pos != null ? '${pos.latitude.toStringAsFixed(5)}, ${pos.longitude.toStringAsFixed(5)}' : '—'),
                          valueColor: pos != null ? AppColors.electricBlue : null)),
                        if (pos != null) Icon(Icons.open_in_new_rounded, size: 13, color: AppColors.electricBlue),
                      ]),
                    ),
                  ])),
                  const SizedBox(width: 12),
                  Speedometer(speedKmh: spd, size: 100),
                ]),
                if (pos != null) ...[
                  const SizedBox(height: 12),
                  Row(children: [
                    if (pos.ignition != null)
                      _InfoChip(Icons.power_settings_new_rounded,
                        pos.ignition! ? 'IGN On' : 'IGN Off',
                        pos.ignition! ? AppColors.successGreen : AppColors.text3Of(context)),
                    if (pos.satellites != null) ...[
                      const SizedBox(width: 8),
                      _InfoChip(Icons.satellite_alt, '${pos.satellites} sat', AppColors.expired),
                    ],
                    if (pos.rssi != null) ...[
                      const SizedBox(width: 8),
                      _InfoChip(Icons.signal_cellular_alt, '${pos.rssi}%',
                        (pos.rssi ?? 0) > 50 ? AppColors.successGreen : AppColors.warningAmber),
                    ],
                    if (pos.power != null) ...[
                      const SizedBox(width: 8),
                      _InfoChip(Icons.electric_bolt_rounded, '${pos.power!.toStringAsFixed(1)}V', AppColors.warningAmber),
                    ],
                  ]),
                ],
              ]),
            ),
          ) : const SizedBox.shrink(),
        ),
      ])),
    );
  }
}

class _CircleBtn extends StatelessWidget {
  final IconData icon;
  final Color? color;
  final VoidCallback onTap;
  const _CircleBtn({required this.icon, required this.onTap, this.color});
  @override
  Widget build(BuildContext context) => TvFocusable(
    ringRadius: 12,
    focusScale: 1.08,
    onActivate: onTap,
    child: Container(
      width: 36, height: 36,
      decoration: BoxDecoration(
        color: color != null ? color!.withOpacity(0.14) : AppColors.text4Of(context).withOpacity(0.10),
        borderRadius: BorderRadius.circular(12)),
      child: Icon(icon, size: 16, color: color ?? AppColors.text1Of(context)),
    ),
  );
}

class _MapBtn extends StatelessWidget {
  final IconData icon;
  final VoidCallback onTap;
  final String? label;
  const _MapBtn({required this.icon, required this.onTap, this.label});
  @override
  Widget build(BuildContext context) => GlassCard(
    level: GlassLevel.nav,
    radius: AppRadius.small,
    padding: EdgeInsets.zero,
    onTap: onTap,
    child: SizedBox(
      width: 44, height: label != null ? 52 : 44,
      child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
        Icon(icon, size: 20, color: AppColors.text2Of(context)),
        if (label != null) Text(label!, style: TextStyle(fontSize: 8, color: AppColors.text3Of(context), fontWeight: FontWeight.w600)),
      ]),
    ),
  );
}

class _InfoRow extends StatelessWidget {
  final IconData icon;
  final String value;
  final Color? valueColor;
  const _InfoRow(this.icon, this.value, {this.valueColor});
  @override
  Widget build(BuildContext context) => Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
    Icon(icon, size: 16, color: AppColors.text4Of(context)),
    const SizedBox(width: 8),
    Expanded(child: Text(value, style: TextStyle(fontSize: 13,
      color: valueColor ?? AppColors.text1Of(context),
      fontWeight: valueColor != null ? FontWeight.w700 : FontWeight.w500))),
  ]);
}

class _InfoChip extends StatelessWidget {
  final IconData icon;
  final String label;
  final Color color;
  const _InfoChip(this.icon, this.label, this.color);
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
    decoration: BoxDecoration(color: color.withOpacity(0.14), borderRadius: BorderRadius.circular(20)),
    child: Row(mainAxisSize: MainAxisSize.min, children: [
      Icon(icon, size: 13, color: color),
      const SizedBox(width: 4),
      Text(label, style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: color)),
    ]),
  );
}
