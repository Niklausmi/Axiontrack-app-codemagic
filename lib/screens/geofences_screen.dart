// lib/screens/geofences_screen.dart — v4 (glassmorphism, §20 of brief)
// Uses the existing Geofence model + ApiService.getGeofences(). Area strings
// are parsed defensively (Traccar-style WKT: CIRCLE(...) / POLYGON((...))) —
// if a geofence's area can't be parsed, it still lists fine, just without a
// map preview.
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import '../services/app_state.dart';
import '../models/api_models.dart';
import '../utils/theme.dart';
import '../utils/tv.dart';
import '../widgets/glass_widgets.dart';

// ── WKT parsing (defensive — returns null on anything unexpected) ──────────
class _ParsedArea {
  final bool isCircle;
  final LatLng center;
  final double radiusMeters; // circle only
  final List<LatLng> points; // polygon only
  _ParsedArea.circle(this.center, this.radiusMeters) : isCircle = true, points = const [];
  _ParsedArea.polygon(this.points) : isCircle = false, center = points.isNotEmpty ? points.first : const LatLng(0, 0), radiusMeters = 0;
}

_ParsedArea? _parseArea(String area) {
  try {
    final trimmed = area.trim();
    if (trimmed.toUpperCase().startsWith('CIRCLE')) {
      final inner = trimmed.substring(trimmed.indexOf('(') + 1, trimmed.lastIndexOf(')'));
      final parts = inner.split(',');
      if (parts.length != 2) return null;
      final latLon = parts[0].trim().split(RegExp(r'\s+'));
      if (latLon.length != 2) return null;
      final lat = double.parse(latLon[0]);
      final lon = double.parse(latLon[1]);
      final radius = double.parse(parts[1].trim());
      return _ParsedArea.circle(LatLng(lat, lon), radius);
    }
    if (trimmed.toUpperCase().startsWith('POLYGON')) {
      final inner = trimmed.substring(trimmed.indexOf('((') + 2, trimmed.lastIndexOf('))'));
      final pts = inner.split(',').map((pair) {
        final xy = pair.trim().split(RegExp(r'\s+'));
        return LatLng(double.parse(xy[0]), double.parse(xy[1]));
      }).toList();
      if (pts.length < 3) return null;
      return _ParsedArea.polygon(pts);
    }
  } catch (_) {}
  return null;
}

class GeofencesScreen extends StatefulWidget {
  const GeofencesScreen({super.key});
  @override
  State<GeofencesScreen> createState() => _GeofencesScreenState();
}

class _GeofencesScreenState extends State<GeofencesScreen> {
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() { _loading = true; _error = null; });
    final state = context.read<AppState>();
    try {
      // Piggyback on AppState.refresh() which already fetches geofences
      // non-blockingly; if the endpoint isn't supported we still stop
      // the spinner and show whatever's in state (possibly empty).
      await state.refresh();
    } catch (e) {
      _error = e.toString().replaceAll('Exception: ', '');
    }
    if (mounted) setState(() => _loading = false);
  }

  @override
  Widget build(BuildContext context) {
    final geofences = context.watch<AppState>().geofences;

    return AmbientBackground(
      child: Scaffold(
        backgroundColor: Colors.transparent,
        body: SafeArea(child: Column(children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 12),
            child: Row(children: [
              TvFocusable(
                ringRadius: 20,
                onActivate: () => Navigator.pop(context),
                child: Container(width: 36, height: 36,
                  decoration: BoxDecoration(color: AppColors.text4Of(context).withOpacity(0.12), shape: BoxShape.circle),
                  child: Icon(Icons.arrow_back_rounded, size: 18, color: AppColors.text1Of(context)))),
              const SizedBox(width: 12),
              Expanded(child: Text('Geofences', style: AppText.numberLg(context))),
              GlassCard(
                level: GlassLevel.nav,
                radius: AppRadius.pill,
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  const Icon(Icons.fence_rounded, size: 13, color: AppColors.electricBlue),
                  const SizedBox(width: 6),
                  Text('${geofences.length}', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: AppColors.electricBlue)),
                ]),
              ),
              const SizedBox(width: 10),
              // Pull-to-refresh can't be reached with a D-pad.
              TvRefreshButton(onRefresh: _load),
            ]),
          ),

          Expanded(child: _loading
            ? const Center(child: CircularProgressIndicator(color: AppColors.electricBlue, strokeWidth: 2.5))
            : _error != null
              ? GlassErrorState(
                  title: 'Couldn\'t load geofences',
                  message: _error!,
                  onRetry: _load,
                )
              : geofences.isEmpty
                ? GlassEmptyState(
                    icon: Icons.fence_rounded,
                    title: 'No geofences yet',
                    subtitle: 'Geofences created on your fleet server will appear here.',
                    actionLabel: 'Refresh',
                    onAction: _load,
                  )
                : RefreshIndicator(
                    onRefresh: _load,
                    color: AppColors.electricBlue,
                    backgroundColor: AppColors.cardOf(context),
                    child: ListView.builder(
                      padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
                      itemCount: geofences.length,
                      itemBuilder: (ctx, i) {
                        final g = geofences[i];
                        final parsed = _parseArea(g.area);
                        return _GeofenceCard(
                          geofence: g,
                          parsed: parsed,
                          onTap: () => Navigator.push(ctx, MaterialPageRoute(
                            builder: (_) => GeofenceDetailScreen(geofence: g, parsed: parsed))),
                        );
                      },
                    ),
                  ),
          ),
        ])),
      ),
    );
  }
}

class _GeofenceCard extends StatelessWidget {
  final Geofence geofence;
  final _ParsedArea? parsed;
  final VoidCallback onTap;
  const _GeofenceCard({required this.geofence, required this.parsed, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: GlassCard(
        padding: EdgeInsets.zero,
        onTap: onTap,
        glowColor: AppColors.expired,
        glowOpacity: 0.10,
        child: Row(children: [
          // Mini map preview or fallback icon
          ClipRRect(
            borderRadius: const BorderRadius.horizontal(left: Radius.circular(AppRadius.card)),
            child: SizedBox(
              width: 92, height: 92,
              child: parsed != null ? _MiniMap(parsed: parsed!) : Container(
                color: AppColors.expired.withOpacity(0.10),
                child: Icon(Icons.fence_rounded, color: AppColors.expired, size: 30),
              ),
            ),
          ),
          Expanded(child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(geofence.name, style: AppText.subheading(context).copyWith(fontSize: 15)),
              const SizedBox(height: 4),
              Text(
                geofence.description?.isNotEmpty == true ? geofence.description! : 'No description',
                style: AppText.body(context).copyWith(fontSize: 12),
                maxLines: 2, overflow: TextOverflow.ellipsis),
              const SizedBox(height: 8),
              Row(children: [
                Icon(parsed?.isCircle == true ? Icons.circle_outlined : Icons.pentagon_outlined,
                  size: 13, color: AppColors.text4Of(context)),
                const SizedBox(width: 5),
                Text(parsed == null ? 'Unknown shape' : (parsed!.isCircle ? 'Circular zone' : 'Polygon zone'),
                  style: TextStyle(fontSize: 11, color: AppColors.text4Of(context), fontWeight: FontWeight.w600)),
              ]),
            ]),
          )),
          Padding(
            padding: const EdgeInsets.only(right: 12),
            child: Icon(Icons.chevron_right_rounded, color: AppColors.text4Of(context)),
          ),
        ]),
      ),
    );
  }
}

class _MiniMap extends StatelessWidget {
  final _ParsedArea parsed;
  const _MiniMap({required this.parsed});

  @override
  Widget build(BuildContext context) {
    final center = parsed.isCircle ? parsed.center
        : LatLng(
            parsed.points.map((p) => p.latitude).reduce((a, b) => a + b) / parsed.points.length,
            parsed.points.map((p) => p.longitude).reduce((a, b) => a + b) / parsed.points.length,
          );
    return IgnorePointer(
      child: FlutterMap(
        options: MapOptions(initialCenter: center, initialZoom: 14),
        children: [
          TileLayer(urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
            userAgentPackageName: 'com.axiontrack.technology'),
          if (parsed.isCircle) CircleLayer(circles: [
            CircleMarker(point: parsed.center, radius: parsed.radiusMeters,
              useRadiusInMeter: true,
              color: AppColors.expired.withOpacity(0.25),
              borderColor: AppColors.expired, borderStrokeWidth: 2),
          ]),
          if (!parsed.isCircle) PolygonLayer(polygons: [
            Polygon(points: parsed.points,
              color: AppColors.expired.withOpacity(0.25),
              borderColor: AppColors.expired, borderStrokeWidth: 2),
          ]),
        ],
      ),
    );
  }
}

// ── Geofence Detail ─────────────────────────────────────────────────────────
class GeofenceDetailScreen extends StatelessWidget {
  final Geofence geofence;
  final _ParsedArea? parsed;
  const GeofenceDetailScreen({super.key, required this.geofence, required this.parsed});

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    // Vehicles currently reported inside this geofence, if events reference it
    final relatedEvents = state.events.where((e) => e.geofenceId == geofence.id).length;

    return AmbientBackground(
      child: Scaffold(
        backgroundColor: Colors.transparent,
        body: SafeArea(child: Column(children: [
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
              Expanded(child: Text(geofence.name, style: AppText.subheading(context).copyWith(fontSize: 18))),
            ]),
          ),

          Expanded(child: ListView(padding: const EdgeInsets.all(16), children: [
            if (parsed != null) Container(
              height: 220,
              decoration: BoxDecoration(borderRadius: BorderRadius.circular(AppRadius.cardLg),
                boxShadow: [BoxShadow(color: Colors.black.withOpacity(0.08), blurRadius: 14)]),
              clipBehavior: Clip.antiAlias,
              child: _MiniMap(parsed: parsed!),
            ) else GlassCard(
              radius: AppRadius.cardLg,
              padding: EdgeInsets.zero,
              child: SizedBox(height: 160, child: Center(
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  Icon(Icons.map_outlined, size: 28, color: AppColors.text4Of(context)),
                  const SizedBox(height: 8),
                  Text('Zone shape unavailable', style: AppText.body(context).copyWith(fontSize: 13)),
                ]),
              )),
            ),
            const SizedBox(height: 16),

            GlassCard(
              padding: const EdgeInsets.all(16),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('Details', style: AppText.subheading(context).copyWith(fontSize: 16)),
                const SizedBox(height: 14),
                _Row(context, Icons.label_outline_rounded, 'NAME', geofence.name),
                const Divider(height: 18, color: AppColors.divider),
                _Row(context, Icons.description_outlined, 'DESCRIPTION',
                  geofence.description?.isNotEmpty == true ? geofence.description! : 'No description provided'),
                const Divider(height: 18, color: AppColors.divider),
                _Row(context, Icons.category_outlined, 'SHAPE',
                  parsed == null ? 'Unknown' : (parsed!.isCircle ? 'Circular zone' : 'Polygon zone')),
                if (parsed?.isCircle == true) ...[
                  const Divider(height: 18, color: AppColors.divider),
                  _Row(context, Icons.straighten_rounded, 'RADIUS', '${parsed!.radiusMeters.round()} m'),
                ],
                const Divider(height: 18, color: AppColors.divider),
                _Row(context, Icons.notifications_outlined, 'RELATED ALERTS TODAY', '$relatedEvents'),
              ]),
            ),
          ])),
        ])),
      ),
    );
  }

  Widget _Row(BuildContext context, IconData icon, String label, String value) => Row(children: [
    Container(width: 36, height: 36,
      decoration: BoxDecoration(color: AppColors.electricBlue.withOpacity(0.10), borderRadius: BorderRadius.circular(10)),
      child: Icon(icon, size: 18, color: AppColors.electricBlue)),
    const SizedBox(width: 12),
    Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text(label, style: AppText.label(context)),
      const SizedBox(height: 2),
      Text(value, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: AppColors.text1Of(context))),
    ])),
  ]);
}
