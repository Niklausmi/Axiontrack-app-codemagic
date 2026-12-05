// lib/screens/settings_screen.dart
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../services/app_state.dart';
import '../utils/theme.dart';
import '../widgets/glass_widgets.dart';

class NotificationSettingsScreen extends StatelessWidget {
  const NotificationSettingsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();

    return AmbientBackground(
      child: Scaffold(
        backgroundColor: Colors.transparent,
        appBar: AppBar(
          title: const Text('Notification Preferences'),
          foregroundColor: AppColors.text1Of(context),
        ),
        body: ListView(
          padding: const EdgeInsets.all(16),
          children: [

            // ── Per-event preferences ─────────────────────────────
            Padding(
              padding: const EdgeInsets.only(bottom: 10, left: 4),
              child: Text('NOTIFICATION PREFERENCES', style: AppText.label(context)),
            ),

            ...state.eventPrefs.entries.map((entry) {
              final meta = eventMeta(entry.key);
              return Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: GlassCard(
                  padding: const EdgeInsets.all(16),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Row(children: [
                      Icon(meta['icon'] as IconData,
                          color: Color(meta['color'] as int), size: 20),
                      const SizedBox(width: 8),
                      Text(meta['label'] as String, style: AppText.subheading(context)),
                    ]),
                    const SizedBox(height: 12),
                    _NotifRow(
                        label: 'Show in Feed',
                        value: entry.value.showInApp,
                        onChanged: (v) => state.setEventPref(entry.key, showInApp: v)),
                    const SizedBox(height: 10),
                    _NotifRow(
                        label: 'Push Notifications',
                        value: entry.value.pushEnabled,
                        onChanged: (v) => state.setEventPref(entry.key, pushEnabled: v)),
                  ]),
                ),
              );
            }),
          ],
        ),
      ),
    );
  }
}


class _NotifRow extends StatelessWidget {
  final String label;
  final bool value;
  final ValueChanged<bool> onChanged;
  const _NotifRow({required this.label, required this.value, required this.onChanged});
  @override
  Widget build(BuildContext context) => Row(children: [
    Text(label, style: AppText.body(context).copyWith(fontSize: 14)),
    const Spacer(),
    Switch(
      value: value,
      onChanged: onChanged,
      activeColor: AppColors.electricBlue,
    ),
  ]);
}

