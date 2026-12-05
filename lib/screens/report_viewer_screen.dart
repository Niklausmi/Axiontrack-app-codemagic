// lib/screens/report_viewer_screen.dart
//
// Full-screen result view for the Reports tab's tiles
// (vehicle_detail_screen.dart's _ReportsTab). Every report here is scoped
// to the single device the tab was opened from — the backend has no
// fleet-wide/multi-device report endpoint (see api_service.dart's header
// comment on GET /api/reports/*), so there's no "Fleet Summary" backing
// data; the Reports tab renamed that tile to "Stop Report" (GET
// /api/reports/stops) instead of faking fleet-wide numbers.
//
// ReportKind.master needs no network call at all — it's just the
// already-loaded Device object (plus its latest cached position, if any)
// formatted for reading/export, so it renders instantly.
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../services/app_state.dart';
import '../models/api_models.dart';
import '../utils/theme.dart';
import '../utils/external_maps.dart';
import '../widgets/glass_widgets.dart';

enum ReportKind { master, summary, trips, stops, speed, alerts }

class ReportViewerScreen extends StatefulWidget {
  final Device device;
  final ReportKind kind;
  final String title;
  final DateTime from;
  final DateTime to;

  const ReportViewerScreen({
    super.key,
    required this.device,
    required this.kind,
    required this.title,
    required this.from,
    required this.to,
  });

  @override
  State<ReportViewerScreen> createState() => _ReportViewerScreenState();
}

class _ReportViewerScreenState extends State<ReportViewerScreen> {
  bool _loading = true;
  String? _error;

  ReportSummary? _summary;
  List<Trip> _trips = [];
  List<TripStop> _stops = [];
  List<AppEvent> _alerts = [];

  @override
  void initState() {
    super.initState();
    if (widget.kind == ReportKind.master) {
      _loading = false; // static device fields — nothing to fetch
    } else {
      _load();
    }
  }

  Future<void> _load() async {
    setState(() { _loading = true; _error = null; });
    final svc = context.read<AppState>().service;
    if (svc == null) {
      if (mounted) setState(() { _loading = false; _error = 'Not connected to server'; });
      return;
    }
    try {
      switch (widget.kind) {
        case ReportKind.master:
          break;
        case ReportKind.summary:
          _summary = await svc.getSummary(deviceId: widget.device.id, from: widget.from, to: widget.to);
          break;
        case ReportKind.trips:
          _trips = await svc.getTrips(deviceId: widget.device.id, from: widget.from, to: widget.to);
          break;
        case ReportKind.speed:
          // No dedicated speed-report endpoint on the backend — built from
          // the same per-trip data as the Trip Report, just re-sorted by
          // top speed instead of chronologically, plus the range's overall
          // max/avg pulled from the summary endpoint.
          final trips = await svc.getTrips(deviceId: widget.device.id, from: widget.from, to: widget.to);
          final summary = await svc.getSummary(deviceId: widget.device.id, from: widget.from, to: widget.to);
          trips.sort((a, b) => b.maxSpeed.compareTo(a.maxSpeed));
          _trips = trips;
          _summary = summary;
          break;
        case ReportKind.stops:
          _stops = await svc.getStops(deviceId: widget.device.id, from: widget.from, to: widget.to);
          break;
        case ReportKind.alerts:
          _alerts = await svc.getEvents(from: widget.from, to: widget.to, deviceIds: [widget.device.id]);
          _alerts.sort((a, b) => (b.serverTime ?? DateTime(0)).compareTo(a.serverTime ?? DateTime(0)));
          break;
      }
    } catch (e) {
      if (mounted) setState(() => _error = e.toString().replaceAll('Exception: ', ''));
    }
    if (mounted) setState(() => _loading = false);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.bg(context),
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        foregroundColor: AppColors.text1Of(context),
        title: Text(widget.title,
          style: TextStyle(fontWeight: FontWeight.w800, fontSize: 17, color: AppColors.text1Of(context))),
        actions: [
          if (widget.kind != ReportKind.master)
            IconButton(icon: const Icon(Icons.refresh_rounded), onPressed: _loading ? null : _load),
        ],
      ),
      body: SafeArea(child: _buildBody(context)),
    );
  }

  Widget _buildBody(BuildContext context) {
    if (_loading) {
      return const Center(child: CircularProgressIndicator(color: AppColors.primary, strokeWidth: 2));
    }
    if (_error != null) {
      return ListView(children: [
        Padding(
          padding: const EdgeInsets.all(24),
          child: Column(children: [
            const Icon(Icons.error_outline_rounded, size: 36, color: AppColors.criticalRed),
            const SizedBox(height: 12),
            Text(_error!, textAlign: TextAlign.center,
              style: const TextStyle(color: AppColors.criticalRed, fontSize: 13)),
            const SizedBox(height: 16),
            OutlinedButton.icon(
              onPressed: _load,
              icon: const Icon(Icons.refresh_rounded, size: 16),
              label: const Text('Retry'),
              style: OutlinedButton.styleFrom(
                foregroundColor: AppColors.criticalRed,
                side: BorderSide(color: AppColors.criticalRed.withOpacity(0.5)),
              ),
            ),
          ]),
        ),
      ]);
    }

    switch (widget.kind) {
      case ReportKind.master: return _MasterView(device: widget.device);
      case ReportKind.summary: return _SummaryView(device: widget.device, from: widget.from, to: widget.to, summary: _summary!);
      case ReportKind.trips: return _TripsView(from: widget.from, to: widget.to, trips: _trips);
      case ReportKind.speed: return _SpeedView(from: widget.from, to: widget.to, trips: _trips, summary: _summary);
      case ReportKind.stops: return _StopsView(from: widget.from, to: widget.to, stops: _stops);
      case ReportKind.alerts: return _AlertsView(from: widget.from, to: widget.to, alerts: _alerts);
    }
  }
}

// ── Shared bits ─────────────────────────────────────────────────────────

class _RangeBanner extends StatelessWidget {
  final DateTime from; final DateTime to;
  const _RangeBanner({required this.from, required this.to});
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
    child: Row(children: [
      Icon(Icons.date_range_rounded, size: 14, color: AppColors.text4Of(context)),
      const SizedBox(width: 6),
      Text('${fmtDateShort(from)} – ${fmtDateShort(to)}',
        style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: AppColors.text3Of(context))),
    ]),
  );
}

class _EmptyState extends StatelessWidget {
  final String text;
  const _EmptyState(this.text);
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 60),
    child: Center(child: Text(text, style: TextStyle(color: AppColors.text3Of(context)))),
  );
}

class _StatBox extends StatelessWidget {
  final String label; final String value; final Color color;
  const _StatBox(this.label, this.value, this.color);
  @override
  Widget build(BuildContext context) => Column(children: [
    Text(value, style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: color)),
    const SizedBox(height: 2),
    Text(label, style: TextStyle(fontSize: 10.5, color: AppColors.text3Of(context), fontWeight: FontWeight.w600)),
  ]);
}

class _InfoRow extends StatelessWidget {
  final String label; final String value;
  const _InfoRow(this.label, this.value);
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 9),
    child: Row(children: [
      SizedBox(width: 120, child: Text(label,
        style: TextStyle(fontSize: 12.5, color: AppColors.text3Of(context), fontWeight: FontWeight.w600))),
      Expanded(child: Text(value,
        style: TextStyle(fontSize: 13.5, color: AppColors.text1Of(context), fontWeight: FontWeight.w700))),
    ]),
  );
}

// ── Vehicle Master ──────────────────────────────────────────────────────

class _MasterView extends StatelessWidget {
  final Device device;
  const _MasterView({required this.device});
  @override
  Widget build(BuildContext context) {
    final pos = context.watch<AppState>().posFor(device.id);
    return ListView(padding: const EdgeInsets.all(16), children: [
      GlassCard(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
        child: Column(children: [
          _InfoRow('Name', device.name),
          const Divider(height: 1),
          _InfoRow('IMEI / ID', device.uniqueId.isNotEmpty ? device.uniqueId : '—'),
          const Divider(height: 1),
          _InfoRow('Status', device.status[0].toUpperCase() + device.status.substring(1)),
          const Divider(height: 1),
          _InfoRow('Model', device.model ?? '—'),
          const Divider(height: 1),
          _InfoRow('Category', device.category ?? '—'),
          const Divider(height: 1),
          _InfoRow('Contact', device.contact ?? '—'),
          const Divider(height: 1),
          _InfoRow('Phone', device.phone ?? '—'),
          const Divider(height: 1),
          _InfoRow('Last Update', device.lastUpdate != null ? fmtDateTime(device.lastUpdate!.toLocal()) : '—'),
        ]),
      ),
      if (pos != null) ...[
        const SizedBox(height: 16),
        Text('Latest Telemetry', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: AppColors.text1Of(context))),
        const SizedBox(height: 10),
        GlassCard(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
          child: Column(children: [
            _InfoRow('Odometer', pos.odometer != null ? '${(pos.odometer! / 1000).toStringAsFixed(1)} km' : '—'),
            const Divider(height: 1),
            _InfoRow('Ignition', pos.ignition == null ? '—' : (pos.ignition! ? 'On' : 'Off')),
            const Divider(height: 1),
            _InfoRow('Satellites', pos.satellites?.toString() ?? '—'),
            const Divider(height: 1),
            _InfoRow('GSM Signal', pos.gsmSignal != null ? '${pos.gsmSignal}/5' : '—'),
            const Divider(height: 1),
            _InfoRow('Ext. Voltage', pos.power != null ? '${pos.power!.toStringAsFixed(1)} V' : '—'),
            const Divider(height: 1),
            _InfoRow('Fix Time', pos.fixTime != null ? fmtDateTime(pos.fixTime!.toLocal()) : '—'),
          ]),
        ),
      ],
    ]);
  }
}

// ── Daily / Range Summary ───────────────────────────────────────────────

class _SummaryView extends StatelessWidget {
  final Device device; final DateTime from; final DateTime to; final ReportSummary summary;
  const _SummaryView({required this.device, required this.from, required this.to, required this.summary});
  @override
  Widget build(BuildContext context) => ListView(padding: const EdgeInsets.only(top: 8), children: [
    _RangeBanner(from: from, to: to),
    Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: GlassCard(
        padding: const EdgeInsets.all(16),
        glowColor: AppColors.electricBlue,
        glowOpacity: 0.10,
        child: Column(children: [
          Row(children: [
            Expanded(child: _StatBox('Distance', fmtKm(summary.distance), AppColors.electricBlue)),
            Expanded(child: _StatBox('Engine Hours', fmtDuration(summary.engineHours), AppColors.electricBlue)),
          ]),
          const SizedBox(height: 16),
          Row(children: [
            Expanded(child: _StatBox('Avg Speed', '${summary.averageSpeedKmh.round()} km/h', AppColors.electricBlue)),
            Expanded(child: _StatBox('Max Speed', '${summary.maxSpeedKmh.round()} km/h', AppColors.electricBlue)),
          ]),
        ]),
      ),
    ),
    Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
      child: Text('Fuel consumption isn\'t tracked yet — no consumption-rate data is available for this device.',
        style: TextStyle(fontSize: 11.5, color: AppColors.text4Of(context))),
    ),
  ]);
}

// ── Trip Report ──────────────────────────────────────────────────────────

class _TripsView extends StatelessWidget {
  final DateTime from; final DateTime to; final List<Trip> trips;
  const _TripsView({required this.from, required this.to, required this.trips});
  @override
  Widget build(BuildContext context) {
    final totalDist = trips.fold(0.0, (s, t) => s + t.distance);
    final totalDur  = trips.fold(0, (s, t) => s + t.duration);
    return ListView(padding: const EdgeInsets.only(top: 8, bottom: 16), children: [
      _RangeBanner(from: from, to: to),
      if (trips.isNotEmpty) Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: GlassCard(
          padding: const EdgeInsets.symmetric(vertical: 14),
          glowColor: AppColors.electricBlue, glowOpacity: 0.10,
          child: Row(children: [
            Expanded(child: _StatBox('Trips', '${trips.length}', AppColors.electricBlue)),
            Expanded(child: _StatBox('Distance', fmtKm(totalDist), AppColors.electricBlue)),
            Expanded(child: _StatBox('Time', fmtDuration(totalDur), AppColors.electricBlue)),
          ]),
        ),
      ),
      const SizedBox(height: 10),
      if (trips.isEmpty) const _EmptyState('No trips in this period'),
      ...trips.map((t) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
        child: GlassCard(
          padding: const EdgeInsets.all(14),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              const Icon(Icons.route_rounded, size: 16, color: AppColors.electricBlue),
              const SizedBox(width: 8),
              Expanded(child: Text(
                t.startTime != null ? fmtDateTime(t.startTime!.toLocal()) : '—',
                style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: AppColors.text1Of(context)))),
              Text(t.durationStr, style: TextStyle(fontSize: 12, color: AppColors.text3Of(context))),
            ]),
            const SizedBox(height: 8),
            Row(children: [
              _MiniStat(Icons.straighten_rounded, fmtKm(t.distance)),
              const SizedBox(width: 14),
              _MiniStat(Icons.speed_rounded, '${t.maxSpeedKmh.round()} km/h max'),
              const SizedBox(width: 14),
              _MiniStat(Icons.trending_up_rounded, '${t.averageSpeedKmh.round()} km/h avg'),
            ]),
          ]),
        ),
      )),
    ]);
  }
}

class _MiniStat extends StatelessWidget {
  final IconData icon; final String text;
  const _MiniStat(this.icon, this.text);
  @override
  Widget build(BuildContext context) => Row(mainAxisSize: MainAxisSize.min, children: [
    Icon(icon, size: 13, color: AppColors.text4Of(context)),
    const SizedBox(width: 4),
    Text(text, style: TextStyle(fontSize: 11.5, color: AppColors.text3Of(context), fontWeight: FontWeight.w600)),
  ]);
}

// ── Speed Report ────────────────────────────────────────────────────────

class _SpeedView extends StatelessWidget {
  final DateTime from; final DateTime to; final List<Trip> trips; final ReportSummary? summary;
  const _SpeedView({required this.from, required this.to, required this.trips, required this.summary});
  @override
  Widget build(BuildContext context) => ListView(padding: const EdgeInsets.only(top: 8, bottom: 16), children: [
    _RangeBanner(from: from, to: to),
    if (summary != null) Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: GlassCard(
        padding: const EdgeInsets.symmetric(vertical: 14),
        glowColor: AppColors.warningAmber, glowOpacity: 0.10,
        child: Row(children: [
          Expanded(child: _StatBox('Top Speed', '${summary!.maxSpeedKmh.round()} km/h', AppColors.warningAmber)),
          Expanded(child: _StatBox('Avg Speed', '${summary!.averageSpeedKmh.round()} km/h', AppColors.warningAmber)),
        ]),
      ),
    ),
    const SizedBox(height: 10),
    Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
      child: Text('FASTEST TRIPS', style: TextStyle(fontSize: 10, fontWeight: FontWeight.w700,
        color: AppColors.text4Of(context), letterSpacing: 0.6)),
    ),
    if (trips.isEmpty) const _EmptyState('No trips in this period'),
    ...trips.take(30).toList().asMap().entries.map((entry) {
      final i = entry.key; final t = entry.value;
      return Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
        child: GlassCard(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          child: Row(children: [
            Container(width: 26, height: 26,
              decoration: BoxDecoration(color: AppColors.warningAmber.withOpacity(0.15), shape: BoxShape.circle),
              child: Center(child: Text('${i + 1}', style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: AppColors.warningAmber)))),
            const SizedBox(width: 12),
            Expanded(child: Text(t.startTime != null ? fmtDateTime(t.startTime!.toLocal()) : '—',
              style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: AppColors.text2Of(context)))),
            Text('${t.maxSpeedKmh.round()} km/h', style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: AppColors.warningAmber)),
          ]),
        ),
      );
    }),
  ]);
}

// ── Stop Report ─────────────────────────────────────────────────────────

class _StopsView extends StatelessWidget {
  final DateTime from; final DateTime to; final List<TripStop> stops;
  const _StopsView({required this.from, required this.to, required this.stops});
  @override
  Widget build(BuildContext context) {
    final totalDur = stops.fold(0, (s, t) => s + t.duration);
    return ListView(padding: const EdgeInsets.only(top: 8, bottom: 16), children: [
      _RangeBanner(from: from, to: to),
      if (stops.isNotEmpty) Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: GlassCard(
          padding: const EdgeInsets.symmetric(vertical: 14),
          glowColor: AppColors.text3, glowOpacity: 0.08,
          child: Row(children: [
            Expanded(child: _StatBox('Stops', '${stops.length}', AppColors.text3Of(context))),
            Expanded(child: _StatBox('Total Parked', fmtDuration(totalDur), AppColors.text3Of(context))),
          ]),
        ),
      ),
      const SizedBox(height: 10),
      if (stops.isEmpty) const _EmptyState('No stops in this period'),
      ...stops.map((s) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
        child: GlassCard(
          padding: const EdgeInsets.all(14),
          onTap: (s.latitude != null && s.longitude != null)
              ? () => openInGoogleMaps(context, s.latitude!, s.longitude!)
              : null,
          child: Row(children: [
            Container(width: 36, height: 36,
              decoration: BoxDecoration(color: AppColors.text3.withOpacity(0.12), borderRadius: BorderRadius.circular(10)),
              child: const Icon(Icons.pause_circle_outline_rounded, size: 18, color: AppColors.text3)),
            const SizedBox(width: 12),
            Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(s.startTime != null ? fmtDateTime(s.startTime!.toLocal()) : '—',
                style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: AppColors.text1Of(context))),
              const SizedBox(height: 2),
              Text('Parked ${s.durationStr}', style: TextStyle(fontSize: 11.5, color: AppColors.text3Of(context))),
            ])),
            if (s.latitude != null && s.longitude != null)
              Icon(Icons.open_in_new_rounded, size: 16, color: AppColors.text4Of(context)),
          ]),
        ),
      )),
    ]);
  }
}

// ── Alert Report ─────────────────────────────────────────────────────────

class _AlertsView extends StatelessWidget {
  final DateTime from; final DateTime to; final List<AppEvent> alerts;
  const _AlertsView({required this.from, required this.to, required this.alerts});
  @override
  Widget build(BuildContext context) => ListView(padding: const EdgeInsets.only(top: 8, bottom: 16), children: [
    _RangeBanner(from: from, to: to),
    if (alerts.isEmpty) const _EmptyState('No alerts in this period'),
    ...alerts.map((e) {
      final meta = eventMeta(e.type);
      final col = Color(meta['color'] as int);
      final bg = Color(meta['bg'] as int);
      final t = (e.serverTime ?? e.eventTime)?.toLocal();
      return Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
        child: GlassCard(
          padding: const EdgeInsets.all(14),
          onTap: e.hasLocation ? () => openInGoogleMaps(context, e.latitude!, e.longitude!) : null,
          child: Row(children: [
            Container(width: 36, height: 36,
              decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(10)),
              child: Icon(meta['icon'] as IconData, size: 18, color: col)),
            const SizedBox(width: 12),
            Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(meta['label'] as String, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: AppColors.text1Of(context))),
              const SizedBox(height: 2),
              Text(t != null ? fmtDateTime(t) : '—', style: TextStyle(fontSize: 11.5, color: AppColors.text3Of(context))),
            ])),
            if (e.hasLocation) Icon(Icons.open_in_new_rounded, size: 16, color: AppColors.text4Of(context)),
          ]),
        ),
      );
    }),
  ]);
}