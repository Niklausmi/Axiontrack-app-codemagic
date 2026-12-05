import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import '../services/app_state.dart';
import '../models/api_models.dart';
import '../utils/theme.dart';
import '../utils/version.dart';
import '../utils/external_maps.dart';
import '../utils/tv.dart';
import '../utils/map_dpad.dart';
import '../widgets/glass_widgets.dart';
import 'live_tracking_screen.dart';
import 'history_screen.dart';
import 'settings_screen.dart';
import 'geofences_screen.dart';

// ══════════════════════════════════════════════════════════════════════════
// MAP SCREEN
// ══════════════════════════════════════════════════════════════════════════
class MapScreen extends StatefulWidget {
  const MapScreen({super.key});
  @override
  State<MapScreen> createState() => _MapScreenState();
}

class _MapScreenState extends State<MapScreen> with AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive => true;

  final _mapCtrl = MapController();
  final _searchCtrl = TextEditingController();
  String _query = '';
  bool _showSearch = false;
  Device? _selected;
  int _mapStyle = 0;

  static const _tiles = [
    'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
    'https://server.arcgisonline.com/ArcGIS/rest/services/World_Imagery/MapServer/tile/{z}/{y}/{x}',
  ];

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final state = context.watch<AppState>();

    final searchFiltered = _query.isEmpty
        ? state.devices
        : state.devices.where((d) =>
            d.name.toLowerCase().contains(_query.toLowerCase()) ||
            d.uniqueId.contains(_query)).toList();

    // Build markers
    final markers = state.devices.map((d) {
      final p = state.positions[d.id];
      if (p == null) return null;
      final st  = state.statusFor(d);
      final col = AppColors.forStatus(st);
      final sel = _selected?.id == d.id;
      return Marker(
        point: LatLng(p.latitude, p.longitude),
        width: sel ? 90 : 36,
        height: sel ? 52 : 36,
        child: GestureDetector(
          onTap: () {
            setState(() => _selected = _selected?.id == d.id ? null : d);
            if (_selected != null) {
              _mapCtrl.move(LatLng(p.latitude, p.longitude), 14);
            }
          },
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            if (sel) Container(
              padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
              decoration: BoxDecoration(
                color: AppColors.cardOf(context),
                borderRadius: BorderRadius.circular(8),
                boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.18), blurRadius: 6)],
              ),
              child: Text(d.name,
                style: TextStyle(fontSize: 10, fontWeight: FontWeight.w800, color: col),
                overflow: TextOverflow.ellipsis),
            ),
            if (sel) const SizedBox(height: 2),
            Transform.rotate(
              angle: p.course * 3.14159 / 180,
              child: Icon(Icons.navigation_rounded, color: col, size: sel ? 26 : 22,
                shadows: [Shadow(color: Colors.black.withValues(alpha: 0.25), blurRadius: 4)]),
            ),
          ]),
        ),
      );
    }).whereType<Marker>().toList();

    final firstPos = state.devices.map((d) => state.positions[d.id]).firstWhere((p) => p != null, orElse: () => null);
    final center = firstPos != null ? LatLng(firstPos.latitude, firstPos.longitude) : const LatLng(31.5, 74.3);
    final isTv = TvPlatform.isTv;

    // Selects the vehicle nearest the viewport centre — what OK does when the
    // map itself holds focus, standing in for "tap the pin".
    void selectNearestVehicle() {
      if (_selected != null) return;
      final cam = _mapCtrl.camera.center;
      Device? best;
      double bestDist = double.infinity;
      for (final d in state.devices) {
        final p = state.positions[d.id];
        if (p == null) continue;
        // Equirectangular approximation — good enough to answer "which pin am
        // I looking at" without pulling in a geodesy dependency.
        final dx = (p.longitude - cam.longitude) *
            0.5 *
            (2 - 2 * (cam.latitude.abs() / 90));
        final dy = p.latitude - cam.latitude;
        final dist = dx * dx + dy * dy;
        if (dist < bestDist) {
          bestDist = dist;
          best = d;
        }
      }
      if (best == null) return;
      final p = state.positions[best.id];
      setState(() => _selected = best);
      if (p != null) {
        _mapCtrl.move(
            LatLng(p.latitude, p.longitude), math.max(_mapCtrl.camera.zoom, 13));
      }
    }

    return Stack(children: [
      // Map. On TV this maps the D-pad onto camera moves: arrows pan,
      // +/- and PageUp/PageDown zoom, Home recentres, OK selects the nearest
      // vehicle. It takes initial focus so the remote does something useful
      // the moment the tab opens.
      TvMapDpad(
        controller: _mapCtrl,
        autofocus: isTv,
        onSelect: selectNearestVehicle,
        onRecenter: () => _mapCtrl.move(center, 11),
        child: FlutterMap(
          mapController: _mapCtrl,
          options: MapOptions(
            initialCenter: center,
            initialZoom: 11,
            onTap: (_, __) => setState(() { _selected = null; _showSearch = false; }),
          ),
          children: [
            TileLayer(urlTemplate: _tiles[_mapStyle], userAgentPackageName: 'com.axiontrack.technology'),
            MarkerLayer(markers: markers),
          ],
        ),
      ),

      // Search overlay
      Positioned(top: 0, left: 0, right: 0,
        child: SafeArea(child: Column(children: [
          // Search bar
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
            child: GlassCard(
              level: GlassLevel.nav,
              radius: AppRadius.card,
              padding: EdgeInsets.zero,
              child: Row(children: [
              TvFocusable(
                ringRadius: AppRadius.pill,
                onActivate: () => setState(() => _showSearch = !_showSearch),
                child: const Padding(
                  padding: EdgeInsets.only(left: 14),
                  child: Icon(Icons.search_rounded, color: AppColors.electricBlue, size: 20)),
              ),
              Expanded(child: TvTextField(
                controller: _searchCtrl,
                onChanged: (v) => setState(() { _query = v; _showSearch = v.isNotEmpty; }),
                style: TextStyle(color: AppColors.text1Of(context), fontSize: 14),
                decoration: InputDecoration(
                  hintText: 'Search plate...',
                  hintStyle: TextStyle(color: AppColors.text4Of(context), fontSize: 14),
                  border: InputBorder.none,
                  contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 14),
                ),
              )),
              if (_query.isNotEmpty) TvFocusable(
                ringRadius: AppRadius.pill,
                onActivate: () { _searchCtrl.clear(); setState(() { _query = ''; _showSearch = false; }); },
                child: Padding(
                  padding: const EdgeInsets.only(right: 12),
                  child: Icon(Icons.close_rounded, color: AppColors.text4Of(context), size: 18)),
              ),
              ]),
            ),
          ),

          // Search results dropdown
          if (_showSearch && searchFiltered.isNotEmpty)
            Container(
              margin: const EdgeInsets.fromLTRB(12, 4, 12, 0),
              constraints: const BoxConstraints(maxHeight: 260),
              child: GlassCard(
              level: GlassLevel.sheet,
              padding: EdgeInsets.zero,
              child: ListView.builder(
                shrinkWrap: true,
                padding: const EdgeInsets.symmetric(vertical: 6),
                itemCount: searchFiltered.length,
                itemBuilder: (_, i) {
                  final d  = searchFiltered[i];
                  final st = state.statusFor(d);
                  final col = AppColors.forStatus(st);
                  return TvFocusable(
                    ringRadius: 10,
                    onActivate: () {
                      final p = state.positions[d.id];
                      if (p != null) _mapCtrl.move(LatLng(p.latitude, p.longitude), 14);
                      setState(() { _selected = d; _showSearch = false; _searchCtrl.text = d.name; _query = d.name; });
                    },
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                      child: Row(children: [
                        Container(width: 8, height: 8,
                          decoration: BoxDecoration(color: col, shape: BoxShape.circle)),
                        const SizedBox(width: 12),
                        Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text(d.name, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: AppColors.text1Of(context))),
                          Text(d.model ?? d.uniqueId, style: TextStyle(fontSize: 11, color: AppColors.text3Of(context))),
                        ])),
                        Text(statusLabel(st).toUpperCase(),
                          style: TextStyle(fontSize: 10, fontWeight: FontWeight.w800, color: col, letterSpacing: 0.4)),
                      ]),
                    ),
                  );
                },
              ),
            )),
        ])),
      ),

      // Map controls
      Positioned(right: 12, bottom: _selected != null ? 180 : 60,
        child: Column(children: [
          _MapBtn(icon: Icons.add,     onTap: () => _mapCtrl.move(_mapCtrl.camera.center, _mapCtrl.camera.zoom + 1)),
          const SizedBox(height: 8),
          _MapBtn(icon: Icons.remove,  onTap: () => _mapCtrl.move(_mapCtrl.camera.center, _mapCtrl.camera.zoom - 1)),
          const SizedBox(height: 8),
          _MapBtn(icon: Icons.layers_outlined, onTap: () => setState(() => _mapStyle = 1 - _mapStyle)),
          const SizedBox(height: 8),
          _MapBtn(icon: Icons.my_location_rounded, onTap: () => _mapCtrl.move(center, 11)),
        ]),
      ),

      // Vehicle count badge
      Positioned(bottom: _selected != null ? 180 : 16, left: 12,
        child: GlassCard(
          level: GlassLevel.nav,
          radius: AppRadius.small,
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            const Icon(Icons.directions_car_rounded, size: 14, color: AppColors.electricBlue),
            const SizedBox(width: 6),
            Text('${markers.length} / ${state.devices.length}',
              style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: AppColors.text1Of(context))),
          ]),
        ),
      ),

      // Selected vehicle bottom sheet
      if (_selected != null)
        Positioned(bottom: 0, left: 0, right: 0,
          child: _MapVehicleSheet(
            device: _selected!,
            pos: state.posFor(_selected!.id),
            status: state.statusFor(_selected!),
            onClose: () => setState(() => _selected = null),
            onTrack: () => Navigator.push(context,
              MaterialPageRoute(builder: (_) => LiveTrackingScreen(device: _selected!))),
            onHistory: () => Navigator.push(context,
              MaterialPageRoute(builder: (_) => HistoryScreen(device: _selected!))),
          ),
        ),

      // TV vehicle rail. A remote can't hit a 22px map pin, and panning around
      // hunting for one is miserable — so on TV the fleet is surfaced as a
      // focusable horizontal strip: left/right walks it, OK selects and
      // centres. Hidden while a vehicle is selected, since the context sheet
      // then owns the bottom of the screen.
      if (isTv && _selected == null)
        _VehicleRail(
          devices: state.devices,
          statusFor: state.statusFor,
          posFor: state.posFor,
          onSelect: (d) {
            final p = state.posFor(d.id);
            setState(() => _selected = d);
            if (p != null) {
              _mapCtrl.move(LatLng(p.latitude, p.longitude), 14);
            }
          },
        ),
    ]);
  }
}

/// TV-only horizontal fleet selector. Each chip is a [TvFocusable], so the
/// D-pad walks it and OK opens the vehicle.
class _VehicleRail extends StatelessWidget {
  final List<Device> devices;
  final DeviceStatus Function(Device) statusFor;
  final Position? Function(int) posFor;
  final ValueChanged<Device> onSelect;

  const _VehicleRail({
    required this.devices,
    required this.statusFor,
    required this.posFor,
    required this.onSelect,
  });

  @override
  Widget build(BuildContext context) {
    if (devices.isEmpty) return const SizedBox.shrink();
    return Positioned(
      left: 0, right: 0, bottom: 0,
      child: Container(
        height: 88,
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [
              AppColors.navy.withOpacity(0.0),
              AppColors.navy.withOpacity(0.88),
            ],
          ),
        ),
        child: ListView.separated(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.fromLTRB(12, 14, 12, 10),
          itemCount: devices.length,
          separatorBuilder: (_, __) => const SizedBox(width: 10),
          itemBuilder: (_, i) {
            final d = devices[i];
            final st = statusFor(d);
            final col = AppColors.forStatus(st);
            final p = posFor(d.id);
            return TvFocusable(
              ringRadius: 14,
              focusScale: 1.05,
              onActivate: () => onSelect(d),
              child: Container(
                width: 138,
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                decoration: BoxDecoration(
                  color: AppColors.surfaceNavy2.withOpacity(0.95),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: col.withOpacity(0.55), width: 1.5),
                ),
                child: Row(
                  children: [
                    Container(
                      width: 9, height: 9,
                      decoration: BoxDecoration(color: col, shape: BoxShape.circle),
                    ),
                    const SizedBox(width: 9),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Text(
                            d.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w800,
                              color: Colors.white,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            p == null ? st.name.toUpperCase() : '${p.speedKmh.round()} km/h',
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w600,
                              color: col,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}

class _MapBtn extends StatelessWidget {
  final IconData icon;
  final VoidCallback onTap;
  const _MapBtn({required this.icon, required this.onTap});
  @override
  Widget build(BuildContext context) => GlassCard(
    level: GlassLevel.nav,
    radius: AppRadius.small,
    padding: EdgeInsets.zero,
    onTap: onTap,
    child: SizedBox(width: 42, height: 42,
      child: Icon(icon, size: 20, color: AppColors.text2Of(context))),
  );
}

class _MapVehicleSheet extends StatelessWidget {
  final Device device;
  final Position? pos;
  final DeviceStatus status;
  final VoidCallback onClose, onTrack, onHistory;
  const _MapVehicleSheet({required this.device, required this.pos, required this.status,
    required this.onClose, required this.onTrack, required this.onHistory});
  @override
  Widget build(BuildContext context) {
    final col = AppColors.forStatus(status);
    final spd = pos?.speedKmh.round() ?? 0;
    return Padding(
      padding: const EdgeInsets.fromLTRB(10, 0, 10, 10),
      child: GlassCard(
        level: GlassLevel.sheet,
        radius: AppRadius.sheet,
        glowColor: col,
        glowOpacity: 0.16,
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Row(children: [
            Container(width: 44, height: 44,
              decoration: BoxDecoration(color: col.withOpacity(0.14), shape: BoxShape.circle),
              child: Icon(Icons.directions_car_rounded, color: col, size: 24)),
            const SizedBox(width: 12),
            Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(device.name, style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: col)),
              Text(device.model ?? device.uniqueId, style: AppText.body(context).copyWith(fontSize: 12)),
            ])),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
              decoration: BoxDecoration(color: col.withOpacity(0.14), borderRadius: BorderRadius.circular(20)),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                GlowDot(color: col, size: 6),
                const SizedBox(width: 5),
                Text(statusLabel(status).toUpperCase(),
                  style: TextStyle(fontSize: 10, fontWeight: FontWeight.w800, color: col, letterSpacing: 0.5)),
              ]),
            ),
            const SizedBox(width: 8),
            TvFocusable(ringRadius: 20, onActivate: onClose,
              child: Container(width: 30, height: 30,
                decoration: BoxDecoration(color: AppColors.text4Of(context).withOpacity(0.12), shape: BoxShape.circle),
                child: Icon(Icons.close_rounded, size: 16, color: AppColors.text3Of(context)))),
          ]),
          const SizedBox(height: 12),
          if (pos != null) Row(children: [
            Icon(Icons.access_time_rounded, size: 14, color: AppColors.text4Of(context)),
            const SizedBox(width: 6),
            Text(fmtDateTime(pos!.serverTime), style: AppText.body(context).copyWith(fontSize: 12)),
            const Spacer(),
            Icon(Icons.speed_rounded, size: 14, color: AppColors.text4Of(context)),
            const SizedBox(width: 6),
            Text('$spd km/h', style: AppText.subheading(context).copyWith(fontSize: 12)),
          ]),
          if (pos?.address != null) Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Row(children: [
              const Icon(Icons.location_on_outlined, size: 14, color: AppColors.electricBlue),
              const SizedBox(width: 6),
              Expanded(child: Text(pos!.address!, style: AppText.body(context).copyWith(fontSize: 12),
                maxLines: 1, overflow: TextOverflow.ellipsis)),
            ]),
          ),
          const SizedBox(height: 14),
          Row(children: [
            Expanded(child: ElevatedButton.icon(
              onPressed: onTrack,
              icon: const Icon(Icons.navigation_rounded, size: 16),
              label: const Text('Live Track'),
              style: ElevatedButton.styleFrom(padding: const EdgeInsets.symmetric(vertical: 12)),
            )),
            const SizedBox(width: 10),
            Expanded(child: OutlinedButton.icon(
              onPressed: onHistory,
              icon: const Icon(Icons.history_rounded, size: 16),
              label: const Text('History'),
              style: OutlinedButton.styleFrom(
                padding: const EdgeInsets.symmetric(vertical: 12),
                foregroundColor: AppColors.electricBlue,
                side: const BorderSide(color: AppColors.electricBlue),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
              ),
            )),
          ]),
        ]),
      ),
    );
  }
}

// ══════════════════════════════════════════════════════════════════════════
// ALERTS SCREEN  — All / Unread / Read tabs + Alert Detail
// ══════════════════════════════════════════════════════════════════════════
class AlertsScreen extends StatefulWidget {
  const AlertsScreen({super.key});
  @override
  State<AlertsScreen> createState() => _AlertsScreenState();
}

class _AlertsScreenState extends State<AlertsScreen> with AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive => true;

  int _tab = 0; // 0=All, 1=Unread, 2=Read

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final state  = context.watch<AppState>();
    final devMap = {for (final d in state.devices) d.id: d};

    final filtered = state.events.where((e) {
      final pref = state.eventPrefs[e.type];
      return pref == null || pref.showInApp;
    }).toList();

    final unreadList = filtered.where((e) => !e.read).toList();
    final readList   = filtered.where((e) =>  e.read).toList();
    final allList    = filtered;

    final display = _tab == 0 ? allList : _tab == 1 ? unreadList : readList;

    return AmbientBackground(
      child: Scaffold(
        backgroundColor: Colors.transparent,
        body: SafeArea(child: Column(children: [
          // Header
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 0),
            child: Column(children: [
              Row(children: [
                Text('Events', style: AppText.numberLg(context)),
                const Spacer(),
                if (unreadList.isNotEmpty)
                  TvFocusable(
                    ringRadius: 20,
                    onActivate: () => state.markAllRead(),
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                      decoration: BoxDecoration(
                        color: AppColors.electricBlue.withOpacity(0.12),
                        borderRadius: BorderRadius.circular(20)),
                      child: Row(mainAxisSize: MainAxisSize.min, children: [
                        const Icon(Icons.done_all_rounded, size: 14, color: AppColors.electricBlue),
                        const SizedBox(width: 5),
                        const Text('Mark all', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: AppColors.electricBlue)),
                      ]),
                    ),
                  ),
              ]),
              const SizedBox(height: 12),
              // Tabs
              Row(children: [
                _AlertTab(label: 'All',    count: allList.length,    selected: _tab == 0, onTap: () => setState(() => _tab = 0)),
                const SizedBox(width: 8),
                _AlertTab(label: 'Unread', count: unreadList.length, selected: _tab == 1, onTap: () => setState(() => _tab = 1), badge: true),
                const SizedBox(width: 8),
                _AlertTab(label: 'Read',   count: readList.length,   selected: _tab == 2, onTap: () => setState(() => _tab = 2)),
              ]),
              const SizedBox(height: 12),
            ]),
          ),

          // List
          Expanded(child: display.isEmpty
            ? Center(child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                Icon(Icons.notifications_none_rounded, size: 56, color: AppColors.text4Of(context)),
                const SizedBox(height: 12),
                Text('No events', style: AppText.body(context).copyWith(fontSize: 15)),
              ]))
            : ListView.builder(
                padding: const EdgeInsets.fromLTRB(16, 10, 16, 24),
                itemCount: display.length,
                itemBuilder: (ctx, i) {
                  final e    = display[i];
                  final dev  = devMap[e.deviceId];
                  return TvFocusable(
                    ringRadius: 16,
                    onActivate: () {
                      state.markRead(e.id);
                      Navigator.push(ctx, MaterialPageRoute(
                        builder: (_) => AlertDetailScreen(event: e, device: dev)));
                    },
                    child: _AlertCard(event: e, deviceName: dev?.name ?? 'Device #${e.deviceId}', isRead: e.read),
                  );
                },
              ),
          ),
        ])),
      ),
    );
  }
}

class _AlertTab extends StatelessWidget {
  final String label;
  final int count;
  final bool selected;
  final bool badge;
  final VoidCallback onTap;
  const _AlertTab({required this.label, required this.count, required this.selected,
    required this.onTap, this.badge = false});
  @override
  Widget build(BuildContext context) => TvFocusable(
    ringRadius: 24,
    onActivate: onTap,
    child: AnimatedContainer(
      duration: const Duration(milliseconds: 150),
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 9),
      decoration: BoxDecoration(
        color: selected ? AppColors.electricBlue : AppColors.text4Of(context).withOpacity(0.08),
        borderRadius: BorderRadius.circular(24),
      ),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        Text(label, style: TextStyle(
          fontSize: 13, fontWeight: FontWeight.w700,
          color: selected ? Colors.white : AppColors.text3Of(context))),
        if (badge && count > 0) ...[
          const SizedBox(width: 6),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
            decoration: BoxDecoration(
              color: selected ? Colors.white.withOpacity(0.3) : AppColors.criticalRed,
              borderRadius: BorderRadius.circular(10)),
            child: Text('$count', style: const TextStyle(
              fontSize: 10, fontWeight: FontWeight.w800, color: Colors.white)),
          ),
        ],
      ]),
    ),
  );
}

class _AlertCard extends StatelessWidget {
  final AppEvent event;
  final String deviceName;
  final bool isRead;
  const _AlertCard({required this.event, required this.deviceName, required this.isRead});

  @override
  Widget build(BuildContext context) {
    final meta = eventMeta(event.type);
    final col  = Color(meta['color'] as int);
    final lat  = event.latitude;
    final lon  = event.longitude;
    final spd  = event.speedKnots; // knots — multiplied by 1.852 below

    final actualTime = event.eventTime ?? event.serverTime;

    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: GlassCard(
        radius: AppRadius.card,
        glowOpacity: isRead ? 0 : 0.12,
        glowColor: isRead ? null : col,
        padding: const EdgeInsets.all(14),
        child: Row(children: [
          Container(width: 44, height: 44,
            decoration: BoxDecoration(color: col.withOpacity(0.14), borderRadius: BorderRadius.circular(14)),
            child: Icon(meta['icon'] as IconData, color: col, size: 22)),
          const SizedBox(width: 12),
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Expanded(
                  child: Text(meta['label'] as String,
                    style: TextStyle(fontSize: 13, fontWeight: isRead ? FontWeight.w600 : FontWeight.w800, color: AppColors.text1Of(context)),
                    maxLines: 1, overflow: TextOverflow.ellipsis),
                ),
                const SizedBox(width: 8),
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(timeAgo(actualTime), style: TextStyle(fontSize: 11, color: AppColors.text4Of(context))),
                    if (!isRead) ...[
                      const SizedBox(width: 6),
                      const GlowDot(color: AppColors.electricBlue, size: 6),
                    ],
                  ],
                ),
              ],
            ),
            const SizedBox(height: 3),
            Text(deviceName, style: TextStyle(fontSize: 12, color: AppColors.text3Of(context))),
            if (lat != null && lon != null) Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Row(children: [
                Icon(Icons.location_on_outlined, size: 12, color: AppColors.text4Of(context)),
                const SizedBox(width: 4),
                Text('${lat.toStringAsFixed(4)}, ${lon.toStringAsFixed(4)}',
                  style: TextStyle(fontSize: 11, color: AppColors.text4Of(context))),
                if (spd != null) ...[
                  const SizedBox(width: 10),
                  Icon(Icons.speed_rounded, size: 12, color: AppColors.text4Of(context)),
                  const SizedBox(width: 4),
                  Text('${(spd * 1.852).round()} km/h',
                    style: TextStyle(fontSize: 11, color: AppColors.text4Of(context))),
                ],
              ]),
            ),
          ])),
        ]),
      ),
    );
  }
}

// ══════════════════════════════════════════════════════════════════════════
// ALERT DETAIL SCREEN
// ══════════════════════════════════════════════════════════════════════════
class AlertDetailScreen extends StatelessWidget {
  final AppEvent event;
  final Device? device;
  const AlertDetailScreen({super.key, required this.event, required this.device});

  @override
  Widget build(BuildContext context) {
    final meta  = eventMeta(event.type);
    final col   = Color(meta['color'] as int);

    // Position snapshot comes from top-level fields on the event (joined
    // from the positions table server-side), not from event.attributes.
    final lat   = event.latitude;
    final lon   = event.longitude;
    final spd   = event.speedKnots; // knots — multiplied by 1.852 below
    final hasLoc = event.hasLocation;

    final actualTime = event.eventTime ?? event.serverTime;

    return AmbientBackground(
      child: Scaffold(
        backgroundColor: Colors.transparent,
        body: SafeArea(child: Column(children: [
        // Header
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
          child: Row(children: [
            TvFocusable(
              ringRadius: 20,
              onActivate: () => Navigator.pop(context),
              child: Container(width: 36, height: 36,
                decoration: BoxDecoration(color: AppColors.text4Of(context).withOpacity(0.12), shape: BoxShape.circle),
                child: Icon(Icons.arrow_back_rounded, size: 18, color: AppColors.text1Of(context)))),
            const SizedBox(width: 12),
            Text('Alert Details', style: AppText.subheading(context).copyWith(fontSize: 18)),
          ]),
        ),

        Expanded(child: ListView(padding: const EdgeInsets.all(16), children: [
          // Event card
          GlassCard(
            radius: AppRadius.cardLg,
            glowColor: col,
            glowOpacity: 0.14,
            padding: const EdgeInsets.all(16),
            child: Row(children: [
              Container(width: 52, height: 52,
                decoration: BoxDecoration(color: col.withOpacity(0.14), borderRadius: BorderRadius.circular(16)),
                child: Icon(meta['icon'] as IconData, color: col, size: 26)),
              const SizedBox(width: 14),
              Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(meta['label'] as String, style: AppText.subheading(context).copyWith(fontSize: 16)),
                const SizedBox(height: 4),
                Text(device?.name ?? 'Unknown', style: AppText.body(context).copyWith(fontSize: 13)),
                const SizedBox(height: 8),
                Row(children: [
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                    decoration: BoxDecoration(
                      color: AppColors.text4Of(context).withOpacity(0.10), borderRadius: BorderRadius.circular(20)),
                    child: Row(mainAxisSize: MainAxisSize.min, children: [
                      Icon(Icons.directions_car_rounded, size: 12, color: AppColors.text3Of(context)),
                      const SizedBox(width: 5),
                      Text(device?.name ?? '—', style: TextStyle(fontSize: 11, color: AppColors.text2Of(context), fontWeight: FontWeight.w600)),
                    ]),
                  ),
                  const SizedBox(width: 8),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                    decoration: BoxDecoration(color: AppColors.electricBlue.withOpacity(0.14), borderRadius: BorderRadius.circular(20)),
                    child: Row(mainAxisSize: MainAxisSize.min, children: [
                      const GlowDot(color: AppColors.electricBlue, size: 6),
                      const SizedBox(width: 5),
                      const Text('open', style: TextStyle(fontSize: 11, color: AppColors.electricBlue, fontWeight: FontWeight.w600)),
                    ]),
                  ),
                ]),
              ])),
            ]),
          ),
          const SizedBox(height: 14),

          // Map
          if (hasLoc) Container(
            height: 200,
            decoration: BoxDecoration(borderRadius: BorderRadius.circular(20),
              boxShadow: [BoxShadow(color: Colors.black.withOpacity(0.08), blurRadius: 12)]),
            clipBehavior: Clip.antiAlias,
            child: Stack(children: [
              FlutterMap(
                options: MapOptions(
                  initialCenter: LatLng(lat!, lon!),
                  initialZoom: 13,
                  interactionOptions: const InteractionOptions(
                    flags: InteractiveFlag.pinchZoom | InteractiveFlag.drag),
                ),
                children: [
                  TileLayer(urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                    userAgentPackageName: 'com.axiontrack.technology'),
                  MarkerLayer(markers: [
                    Marker(
                      point: LatLng(lat, lon),
                      width: 44, height: 44,
                      child: Container(
                        decoration: BoxDecoration(color: col.withOpacity(0.85), shape: BoxShape.circle,
                          border: Border.all(color: Colors.white, width: 2.5),
                          boxShadow: [BoxShadow(color: col.withOpacity(0.4), blurRadius: 8)]),
                        child: Icon(meta['icon'] as IconData, color: Colors.white, size: 20)),
                    ),
                  ]),
                ],
              ),
              Positioned(bottom: 10, right: 10, child: TvFocusable(
                ringRadius: 10,
                onActivate: () => openInGoogleMaps(context, lat, lon),
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(10),
                    boxShadow: [BoxShadow(color: Colors.black.withOpacity(0.12), blurRadius: 8)]),
                  child: Row(mainAxisSize: MainAxisSize.min, children: [
                    const Icon(Icons.open_in_new_rounded, size: 14, color: AppColors.electricBlue),
                    const SizedBox(width: 6),
                    const Text('Open in Maps', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: AppColors.electricBlue)),
                  ]),
                ),
              )),
            ]),
          ) else GlassCard(
            radius: AppRadius.card,
            padding: EdgeInsets.zero,
            child: SizedBox(
              height: 120,
              width: double.infinity,
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(Icons.location_off_rounded, size: 28, color: AppColors.text4Of(context)),
                  const SizedBox(height: 8),
                  Text('Location for event not available', style: AppText.body(context).copyWith(fontSize: 13)),
                ],
              ),
            ),
          ),
          const SizedBox(height: 14),

          // Details card
          GlassCard(
            padding: const EdgeInsets.all(16),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('Details', style: AppText.subheading(context).copyWith(fontSize: 16)),
              const SizedBox(height: 14),
              _DetailItem(Icons.label_outline_rounded, 'EVENT TYPE', meta['label'] as String),
              const Divider(height: 18, color: AppColors.divider),
              _DetailItem(Icons.access_time_rounded, 'OCCURRED AT',
                actualTime != null
                  ? '${_monthName(actualTime.month)} ${actualTime.day}, ${actualTime.year} · ${fmtTimeOnly(actualTime)}'
                  : '—'),
              const Divider(height: 18, color: AppColors.divider),
              _DetailItem(Icons.speed_rounded, 'SPEED',
                spd != null ? '${(spd * 1.852).round()} km/h' : '0 km/h'),
              if (hasLoc) ...[
                const Divider(height: 18, color: AppColors.divider),
                _DetailItem(Icons.location_on_outlined, 'COORDINATES',
                  '${lat!.toStringAsFixed(6)}, ${lon!.toStringAsFixed(6)}'),
              ],
              if (device != null) ...[
                const Divider(height: 18, color: AppColors.divider),
                _DetailItem(Icons.directions_car_rounded, 'VEHICLE', device!.name),
              ],
            ]),
          ),
          const SizedBox(height: 24),
        ])),
        ])),
      ),
    );
  }

  String _monthName(int m) => ['Jan','Feb','Mar','Apr','May','Jun','Jul','Aug','Sep','Oct','Nov','Dec'][m-1];
}

class _DetailItem extends StatelessWidget {
  final IconData icon;
  final String label, value;
  const _DetailItem(this.icon, this.label, this.value);
  @override
  Widget build(BuildContext context) => Row(children: [
    Container(width: 36, height: 36,
      decoration: BoxDecoration(color: AppColors.electricBlue.withOpacity(0.10), borderRadius: BorderRadius.circular(10)),
      child: const Icon(Icons.info_outline_rounded, size: 18, color: AppColors.electricBlue)),
    const SizedBox(width: 12),
    Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text(label, style: AppText.label(context)),
      const SizedBox(height: 2),
      Text(value, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: AppColors.text1Of(context))),
    ])),
  ]);
}

// ══════════════════════════════════════════════════════════════════════════
// SETTINGS SCREEN
// ══════════════════════════════════════════════════════════════════════════
class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final sess  = state.session;

    return AmbientBackground(
      child: Scaffold(
        backgroundColor: Colors.transparent,
        body: SafeArea(child: ListView(children: [
        // Header
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 16),
          child: Text('Settings', style: AppText.numberLg(context)),
        ),

        // Profile card
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 20),
          child: GlassCard(
            radius: AppRadius.cardLg,
            glowColor: AppColors.electricBlue,
            glowOpacity: 0.24,
            padding: EdgeInsets.zero,
            child: Container(
              padding: const EdgeInsets.all(20),
              decoration: BoxDecoration(
                gradient: AppGradients.heroBlue,
                borderRadius: BorderRadius.circular(AppRadius.cardLg),
              ),
              child: Row(children: [
                Container(
                  width: 60, height: 60,
                  decoration: BoxDecoration(
                    color: Colors.white.withOpacity(0.2),
                    shape: BoxShape.circle,
                    border: Border.all(color: Colors.white.withOpacity(0.3), width: 2)),
                  child: const Icon(Icons.person_rounded, color: Colors.white, size: 32)),
                const SizedBox(width: 14),
                Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(sess?.name ?? 'Admin',
                    style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: Colors.white)),
                  const SizedBox(height: 2),
                  Text(sess?.email ?? '—',
                    style: TextStyle(fontSize: 13, color: Colors.white.withOpacity(0.75))),
                  const SizedBox(height: 8),
                  Row(children: [
                    _Badge(sess?.administrator == true ? 'Administrator' : 'User'),
                    const SizedBox(width: 8),
                    _Badge('Axion Track v3'),
                  ]),
                ])),
              ]),
            ),
          ),
        ),

        _SettingsSection(title: 'Fleet', items: [
          _SettingsRow(
            icon: Icons.directions_car_rounded,
            iconBg: AppColors.electricBlue.withOpacity(0.14),
            iconColor: AppColors.electricBlue,
            label: 'Fleet Vehicles',
            trailing: Text('${state.devices.length}',
              style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: AppColors.text1Of(context)))),
          _SettingsRow(
            icon: state.wsConnected ? Icons.wifi_rounded : Icons.wifi_off_rounded,
            iconBg: (state.wsConnected ? AppColors.successGreen : AppColors.criticalRed).withOpacity(0.14),
            iconColor: state.wsConnected ? AppColors.successGreen : AppColors.criticalRed,
            label: 'Live Connection',
            trailing: Row(mainAxisSize: MainAxisSize.min, children: [
              GlowDot(color: state.wsConnected ? AppColors.successGreen : AppColors.criticalRed, size: 7),
              const SizedBox(width: 6),
              Text(state.wsConnected ? 'Connected' : 'Reconnecting',
                style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600,
                  color: state.wsConnected ? AppColors.successGreen : AppColors.criticalRed)),
            ])),
          _SettingsRow(
            icon: Icons.fence_rounded,
            iconBg: AppColors.expired.withOpacity(0.14),
            iconColor: AppColors.expired,
            label: 'Geofences',
            trailing: Text('${state.geofences.length}',
              style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: AppColors.text1Of(context))),
            onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const GeofencesScreen()))),
        ]),

        // Account section
        _SettingsSection(title: 'Account', items: [
          _SettingsRow(icon: Icons.badge_rounded, iconBg: AppColors.expired.withOpacity(0.14), iconColor: AppColors.expired,
            label: 'User ID',
            trailing: Text('#${sess?.id ?? "—"}',
              style: TextStyle(fontSize: 12, color: AppColors.text3Of(context)))),
          _SettingsRow(icon: Icons.notifications_rounded, iconBg: AppColors.warningAmber.withOpacity(0.14), iconColor: AppColors.warningAmber,
            label: 'Notifications', onTap: () {
              Navigator.push(context, MaterialPageRoute(builder: (_) => const NotificationSettingsScreen()));
            }),
          _SettingsRow(icon: Icons.security_rounded, iconBg: AppColors.successGreen.withOpacity(0.14), iconColor: AppColors.successGreen,
            label: 'Change Password',
            // The backend has no self-service password-change endpoint, so
            // explain the real path rather than silently doing nothing.
            onTap: () => showDialog(
              context: context,
              builder: (ctx) => AlertDialog(
                title: const Text('Change password'),
                content: const Text(
                  'Password changes are handled by your fleet '
                  'administrator. Contact them to update the password '
                  'for your Axion Track account.',
                  textAlign: TextAlign.center,
                ),
                actions: [
                  TextButton(
                    onPressed: () => Navigator.pop(ctx),
                    child: const Text('Got it'),
                  ),
                ],
              ),
            )),
        ]),

        // Security section
        _SettingsSection(title: 'Security', items: [
          _SettingsRow(
            icon: Icons.fingerprint_rounded,
            iconBg: AppColors.electricBlue.withOpacity(0.14),
            iconColor: AppColors.electricBlue,
            label: 'Biometric Login',
            trailing: !state.biometricAvailable
              ? Text('Unavailable', style: TextStyle(fontSize: 12, color: AppColors.text4Of(context)))
              : Switch(
                  value: state.biometricEnabled,
                  onChanged: (v) => state.setBiometricEnabled(v),
                  activeColor: AppColors.electricBlue,
                )),
          _SettingsRow(
            icon: Icons.bookmark_rounded,
            iconBg: AppColors.expired.withOpacity(0.14),
            iconColor: AppColors.expired,
            label: 'Remember Me',
            trailing: Switch(
              value: state.rememberMe,
              // Delegated to AppState so the token is cleared from BOTH the
              // Keystore and prefs. Clearing prefs alone left the token in the
              // Keystore and the app auto-logged-in again next launch.
              onChanged: (v) => state.setRememberMe(v),
              activeColor: AppColors.electricBlue,
            )),
        ]),

        // App section
        _SettingsSection(title: 'App', items: [
          _SettingsRow(icon: Icons.info_outline_rounded, iconBg: AppColors.electricBlue.withOpacity(0.14), iconColor: AppColors.electricBlue,
            label: 'Version',
            trailing: Text(kAppVersion, style: TextStyle(fontSize: 12, color: AppColors.text3Of(context)))),

          // TV mode is auto-detected from the leanback system feature, but a
          // manual switch is genuinely useful: it lets you preview the
          // 10-foot layout on a phone, and covers TV boxes that don't
          // advertise android.software.leanback. Cycle Auto → On → Off.
          _SettingsRow(
            icon: Icons.tv_rounded,
            iconBg: AppColors.warningAmber.withOpacity(0.14),
            iconColor: AppColors.warningAmber,
            label: 'TV Mode',
            trailing: Text(
              TvPlatform.isTv ? 'On' : 'Off',
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w700,
                color: AppColors.text3Of(context),
              ),
            ),
            onTap: () => state.setTvMode(!(TvPlatform.isTv)),
          ),
        ]),

        // Appearance section
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 8),
          child: Text('APPEARANCE', style: AppText.label(context)),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
          child: GlassCard(
            padding: const EdgeInsets.all(6),
            child: Row(children: [
              _ThemeOption(label: 'System', icon: Icons.brightness_auto_rounded,
                selected: state.themeMode == ThemeMode.system,
                onTap: () => state.setThemeMode(ThemeMode.system)),
              _ThemeOption(label: 'Light', icon: Icons.light_mode_rounded,
                selected: state.themeMode == ThemeMode.light,
                onTap: () => state.setThemeMode(ThemeMode.light)),
              _ThemeOption(label: 'Dark', icon: Icons.dark_mode_rounded,
                selected: state.themeMode == ThemeMode.dark,
                onTap: () => state.setThemeMode(ThemeMode.dark)),
            ]),
          ),
        ),

        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
          child: GlassCard(
            padding: const EdgeInsets.all(16),
            child: Row(children: [
              Container(width: 38, height: 38,
                decoration: BoxDecoration(
                  gradient: AppGradients.heroBlue,
                  borderRadius: BorderRadius.circular(12)),
                child: const Icon(Icons.satellite_alt_rounded, color: Colors.white, size: 20)),
              const SizedBox(width: 14),
              Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('Powered by',
                  style: TextStyle(fontSize: 10, color: AppColors.text3Of(context), fontWeight: FontWeight.w500)),
                const Text('Axion Track Tech',
                  style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: AppColors.electricBlue)),
              ])),
              Text('© 2026', style: TextStyle(fontSize: 11, color: AppColors.text4Of(context))),
            ]),
          ),
        ),

        // Sign out
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 32),
          child: SizedBox(width: double.infinity, child: ElevatedButton.icon(
            onPressed: () async {
              await context.read<AppState>().logout();
              if (context.mounted) Navigator.pushReplacementNamed(context, '/login');
            },
            icon: const Icon(Icons.logout_rounded, size: 18),
            label: const Text('Sign Out'),
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.criticalRed.withOpacity(0.14),
              foregroundColor: AppColors.criticalRed,
              elevation: 0,
              padding: const EdgeInsets.symmetric(vertical: 14),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
            ),
          )),
        ),
        ])),
      ),
    );
  }
}

class _Badge extends StatelessWidget {
  final String text;
  const _Badge(this.text);
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
    decoration: BoxDecoration(color: Colors.white.withOpacity(0.2), borderRadius: BorderRadius.circular(20)),
    child: Text(text, style: const TextStyle(fontSize: 10, fontWeight: FontWeight.w700, color: Colors.white)),
  );
}

class _SettingsSection extends StatelessWidget {
  final String title;
  final List<Widget> items;
  const _SettingsSection({required this.title, required this.items});
  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
    Padding(
      padding: const EdgeInsets.fromLTRB(20, 4, 20, 8),
      child: Text(title.toUpperCase(), style: AppText.label(context)),
    ),
    Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
      child: GlassCard(
        padding: EdgeInsets.zero,
        child: Column(children: [
          for (int i = 0; i < items.length; i++) ...[
            items[i],
            if (i < items.length - 1) const Divider(height: 1, indent: 66, color: AppColors.divider),
          ],
        ]),
      ),
    ),
  ]);
}

class _ThemeOption extends StatelessWidget {
  final String label;
  final IconData icon;
  final bool selected;
  final VoidCallback onTap;
  const _ThemeOption({required this.label, required this.icon, required this.selected, required this.onTap});
  @override
  Widget build(BuildContext context) => Expanded(
    child: TvFocusable(
      ringRadius: AppRadius.small,
      onActivate: onTap,
      child: AnimatedContainer(
        duration: AppMotion.fast,
        curve: AppMotion.easeOut,
        padding: const EdgeInsets.symmetric(vertical: 12),
        decoration: BoxDecoration(
          color: selected ? AppColors.electricBlue : Colors.transparent,
          borderRadius: BorderRadius.circular(AppRadius.small),
          boxShadow: selected ? [BoxShadow(color: AppColors.electricBlue.withOpacity(0.35), blurRadius: 10)] : null,
        ),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Icon(icon, size: 18, color: selected ? Colors.white : AppColors.text3Of(context)),
          const SizedBox(height: 4),
          Text(label, style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700,
            color: selected ? Colors.white : AppColors.text3Of(context))),
        ]),
      ),
    ),
  );
}

class _SettingsRow extends StatelessWidget {
  final IconData icon;
  final Color iconBg, iconColor;
  final String label;
  final Widget? trailing;
  final VoidCallback? onTap;
  const _SettingsRow({required this.icon, required this.iconBg, required this.iconColor,
    required this.label, this.trailing, this.onTap});
  @override
  Widget build(BuildContext context) {
    // Focusable only when the row actually does something. Rows that just
    // display a value (User ID) would otherwise swallow OK and read as dead
    // to someone navigating with a remote.
    final body = Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
      child: Row(children: [
        Container(width: 38, height: 38,
          decoration: BoxDecoration(color: iconBg, borderRadius: BorderRadius.circular(12)),
          child: Icon(icon, color: iconColor, size: 20)),
        const SizedBox(width: 14),
        Expanded(child: Text(label,
          style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: AppColors.text1Of(context)))),
        if (trailing != null) trailing!
        else if (onTap != null) Icon(Icons.chevron_right_rounded, color: AppColors.text4Of(context), size: 20),
      ]),
    );
    if (onTap == null) return body;
    return TvFocusable(
      ringRadius: 18,
      onActivate: onTap,
      child: body,
    );
  }
}