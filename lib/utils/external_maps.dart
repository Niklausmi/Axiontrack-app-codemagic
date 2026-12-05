// lib/utils/external_maps.dart
// Opens a coordinate in the external Google Maps app (or browser fallback)
// via a plain URL — no Maps SDK / API key needed for this, since it's just
// handing off to whatever maps app the device already has.
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

Future<void> openInGoogleMaps(
  BuildContext context,
  double lat,
  double lon, {
  String? label,
}) async {
  // The current Google Maps URL scheme (`api=1`) only accepts a plain
  // "lat,lng" pair in `query` — it does NOT support the old legacy
  // `q=lat,lng(label)` format. Passing a label in that shape makes Maps
  // treat the whole string as a literal text search instead of coordinates,
  // which is why the label was showing up appended in the search box
  // instead of just dropping a pin. There's no supported way to attach a
  // label here, so the label param is accepted for future use but
  // currently unused — coordinates alone always drop the pin correctly.
  final uri = Uri.parse('https://www.google.com/maps/search/?api=1&query=$lat,$lon');
  try {
    final ok = await launchUrl(uri, mode: LaunchMode.externalApplication);
    if (!ok && context.mounted) _showFailure(context);
  } catch (_) {
    if (context.mounted) _showFailure(context);
  }
}

void _showFailure(BuildContext context) {
  ScaffoldMessenger.of(context).showSnackBar(
    const SnackBar(content: Text('Couldn\'t open Google Maps.')),
  );
}
