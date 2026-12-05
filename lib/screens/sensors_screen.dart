// lib/screens/sensors_screen.dart  — v3 (Defensive Type Parsing + Glassmorphism)
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../services/app_state.dart';
import '../models/api_models.dart';
import '../utils/theme.dart';
import '../widgets/glass_widgets.dart';
import '../widgets/shared_widgets.dart';

double _asDouble(dynamic v) {
  if (v == null) return 0.0;
  if (v is num) return v.toDouble();
  return double.tryParse(v.toString()) ?? 0.0;
}

class SensorsScreen extends StatefulWidget {
  final Device device;
  const SensorsScreen({super.key, required this.device});
  @override
  State<SensorsScreen> createState() => _SensorsScreenState();
}

class _SensorsScreenState extends State<SensorsScreen> {
  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final pos   = state.posFor(widget.device.id);
    final attrs = pos?.attributes ?? {};

    final known = <_SensorDef>[
      _SensorDef('ignition',      'Ignition',        Icons.power_settings_new_rounded,    const Color(0xFF18D889), (v) => v == true || v == 1 || v.toString().toLowerCase() == 'true' ? 'ON' : 'OFF', {'ign', 'ignitionOn'}),
      _SensorDef('charge',        'Charging',        Icons.battery_charging_full_rounded, const Color(0xFF18D889), (v) => v == true || v == 1 || v.toString().toLowerCase() == 'true' ? 'Yes' : 'No'),
      _SensorDef('blocked',       'Immobilizer',     Icons.shield_rounded,                const Color(0xFFFF4D67), (v) => v == true || v == 1 || v.toString().toLowerCase() == 'true' ? 'Blocked' : 'Active', {'immobilizer', 'immobiliser'}),
      _SensorDef('motion',        'Motion',          Icons.directions_run_rounded,        const Color(0xFF1769FF), (v) => v == true || v == 1 || v.toString().toLowerCase() == 'true' ? 'Moving' : 'Still'),
      _SensorDef('power',         'External Voltage', Icons.electric_bolt_rounded,        const Color(0xFFFFB020), (v) => '${_asDouble(v).toStringAsFixed(2)} V', {'extVoltage', 'mainVoltage', 'externalVoltage'}),
      _SensorDef('battery',       'Battery Voltage', Icons.battery_4_bar_rounded,         const Color(0xFF18D889), (v) => '${_asDouble(v).toStringAsFixed(2)} V', {'batteryVoltage', 'battVoltage', 'batVoltage'}),
      _SensorDef('batteryLevel',  'Battery Level',   Icons.battery_4_bar_rounded,         const Color(0xFF18D889), (v) => '${_asDouble(v).round()} %'),
      _SensorDef('sat',           'GPS Satellites',  Icons.satellite_alt_rounded,         const Color(0xFF8B5CF6), (v) => '${_asDouble(v).round()}', {'satellites', 'satcount'}),
      _SensorDef('rssi',          'Network Signal',  Icons.signal_cellular_alt_rounded,   const Color(0xFF1769FF), (v) => '${_asDouble(v).round()} %', {'gsm', 'gsmSignal'}),
      _SensorDef('odometer',      'Odometer',        Icons.speed_rounded,                 const Color(0xFF64748B), (v) => '${(_asDouble(v) / 1000).toStringAsFixed(0)} km'),
      _SensorDef('totalDistance', 'Total Distance',  Icons.route_rounded,                 const Color(0xFF1769FF), (v) => '${(_asDouble(v) / 1000).toStringAsFixed(2)} km'),
      _SensorDef('distance',      'Trip Distance',   Icons.straighten_rounded,            const Color(0xFF64748B), (v) => '${(_asDouble(v) / 1000).toStringAsFixed(2)} km'),
      _SensorDef('hours',         'Engine Hours',    Icons.timer_rounded,                 const Color(0xFF1769FF), (v) => '${_asDouble(v).toStringAsFixed(1)} h'),
      _SensorDef('fuel',          'Fuel Level',      Icons.local_gas_station_rounded,     const Color(0xFFFFB020), (v) => '${_asDouble(v).round()} %', {'fuelLevel', 'fuel1'}),
      _SensorDef('rpm',           'RPM',             Icons.settings_rounded,              const Color(0xFF64748B), (v) => '${_asDouble(v).round()}', {'engineRpm', 'engine_rpm'}),
      _SensorDef('temp1',         'Temperature',     Icons.thermostat_rounded,            const Color(0xFFFF4D67), (v) => '${_asDouble(v).toStringAsFixed(1)} °C', {'temperature', 'temp'}),
      _SensorDef('result',        'Command Result',  Icons.info_outline_rounded,          const Color(0xFF64748B), (v) => '$v'),
    ];

    final knownKeys = {for (final d in known) d.key};
    final aliasToKey = <String, String>{
      for (final d in known)
        for (final a in d.aliases) a: d.key,
    };
    dynamic resolveValue(_SensorDef d) => attrs[d.key] ??
        attrs[d.aliases.firstWhere(attrs.containsKey, orElse: () => '')];

    final present = known.where((d) =>
        attrs.containsKey(d.key) || d.aliases.any(attrs.containsKey)).toList();
    final extra   = attrs.entries
        .where((e) => !knownKeys.contains(e.key) && !aliasToKey.containsKey(e.key))
        .map((e) => _SensorDef(e.key,
              e.key.replaceAllMapped(RegExp(r'([A-Z])'), (m) => ' ${m[0]}').trim(),
              Icons.sensors_rounded, const Color(0xFF64748B), (v) => '$v'))
        .toList();
    final allSensors = [...present, ...extra];

    return AmbientBackground(
      child: Scaffold(
        backgroundColor: Colors.transparent,
        body: SafeArea(child: Column(children: [
          // Header
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
            child: GlassCard(
              level: GlassLevel.nav,
              radius: AppRadius.card,
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              child: Row(children: [
                GestureDetector(
                  onTap: () => Navigator.pop(context),
                  child: Container(
                    width: 36, height: 36,
                    decoration: BoxDecoration(
                      color: AppColors.text4Of(context).withValues(alpha: 0.12),
                      shape: BoxShape.circle,
                    ),
                    child: Icon(Icons.arrow_back_rounded, size: 18, color: AppColors.text1Of(context)),
                  ),
                ),
                Expanded(child: Text('Vehicle Sensors', textAlign: TextAlign.center,
                  style: AppText.subheading(context).copyWith(fontSize: 18))),
                GestureDetector(
                  onTap: () => context.read<AppState>().refresh(),
                  child: Container(
                    width: 36, height: 36,
                    decoration: BoxDecoration(
                      color: AppColors.electricBlue.withValues(alpha: 0.14),
                      shape: BoxShape.circle,
                    ),
                    child: const Icon(Icons.refresh_rounded, size: 18, color: AppColors.electricBlue),
                  ),
                ),
              ]),
            ),
          ),

          // Last updated
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
            child: LastUpdatedBar(lastRefreshed: state.lastRefreshed),
          ),

          Expanded(child: ListView(padding: const EdgeInsets.all(16), children: [
            // Device name + status
            Row(children: [
              Expanded(child: Text(widget.device.name,
                style: AppText.numberLg(context).copyWith(fontSize: 22))),
              StatusBadge(state.statusFor(widget.device)),
            ]),
            const SizedBox(height: 2),
            Text(widget.device.uniqueId,
              style: AppText.label(context).copyWith(letterSpacing: 0.3)),
            const SizedBox(height: 14),

            // Quick stats grid
            if (pos != null) GridView.count(
              crossAxisCount: 2,
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              crossAxisSpacing: 10,
              mainAxisSpacing: 10,
              childAspectRatio: 2.2,
              children: [
                StatTile(label: 'Speed',    value: '${pos.speedKmh.round()} km/h', icon: Icons.speed_rounded,       color: AppColors.electricBlue),
                StatTile(label: 'Course',   value: '${pos.course.round()}°',       icon: Icons.navigation_rounded,  color: AppColors.warningAmber),
                StatTile(label: 'Altitude', value: '${pos.altitude.round()} m',    icon: Icons.terrain_rounded,     color: AppColors.expired),
                StatTile(label: 'GPS Valid',value: pos.valid ? 'Yes' : 'No',       icon: Icons.gps_fixed_rounded,   color: pos.valid ? AppColors.successGreen : AppColors.criticalRed),
              ],
            ),
            const SizedBox(height: 14),

            // Sensors card
            GlassCard(
              level: GlassLevel.card,
              radius: AppRadius.card,
              padding: const EdgeInsets.all(8),
              child: allSensors.isEmpty
                ? const Padding(padding: EdgeInsets.all(32),
                    child: EmptyState(icon: Icons.sensors_off_rounded, message: 'No sensor data available'))
                : Column(children: [
                    for (int i = 0; i < allSensors.length; i++) ...[
                      _SensorRow(def: allSensors[i], value: resolveValue(allSensors[i])),
                      if (i < allSensors.length - 1)
                        Divider(height: 1, indent: 64, color: AppColors.dividerOf(context)),
                    ],
                  ]),
            ),
            const SizedBox(height: 24),
          ])),
        ])),
      ),
    );
  }
}

class _SensorDef {
  final String key, label;
  final IconData icon;
  final Color color;
  final String Function(dynamic) format;
  final Set<String> aliases;
  const _SensorDef(this.key, this.label, this.icon, this.color, this.format, [this.aliases = const {}]);
}

class _SensorRow extends StatelessWidget {
  final _SensorDef def;
  final dynamic value;
  const _SensorRow({required this.def, required this.value});
  @override
  Widget build(BuildContext context) {
    String formatted;
    try { formatted = def.format(value); } catch (_) { formatted = '$value'; }
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      child: Row(children: [
        Container(width: 38, height: 38,
          decoration: BoxDecoration(
            color: def.color.withValues(alpha: 0.14),
            borderRadius: BorderRadius.circular(12),
          ),
          child: Icon(def.icon, color: def.color, size: 20)),
        const SizedBox(width: 14),
        Expanded(child: Text(def.label,
          style: AppText.subheading(context).copyWith(fontSize: 14))),
        Flexible(child: Text(formatted, textAlign: TextAlign.right,
          style: TextStyle(fontSize: 14, color: def.color, fontWeight: FontWeight.w700),
          overflow: TextOverflow.ellipsis)),
      ]),
    );
  }
}
