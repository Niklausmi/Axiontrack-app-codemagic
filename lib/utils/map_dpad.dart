// lib/utils/map_dpad.dart
//
// D-pad control for the flutter_map surfaces.
//
// `flutter_map` is built around touch: pinch to zoom, two-finger drag to
// rotate, drag to pan. A TV remote can do none of those, so the map is given
// an explicit key mapping — arrows pan, +/− / PageUp / PageDown zoom, OK
// selects the vehicle nearest the viewport centre, Home recentres.
//
// The pan maths is a plain Web-Mercator approximation: at zoom `z` one
// logical pixel is `earthCircumference / (2^z * tileSize)` metres at the
// equator, shrinking by cos(latitude) towards the poles.
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';

import 'tv.dart';

/// Metres per logical pixel at [zoom] and [latitude], for the standard
/// 256px tile pyramid.
double _metresPerPixel(double zoom, double latitude) {
  const earthCircumference = 40075016.686;
  final lat = latitude.clamp(-85.0, 85.0);
  final metres = earthCircumference *
      math.cos(lat * math.pi / 180.0) /
      (256.0 * math.pow(2.0, zoom));
  // Near the poles cos() → 0 and the projection degenerates; clamp so panning
  // stays usable instead of producing Infinity.
  return metres.isFinite && metres > 0 ? metres : 1.0;
}

/// Returns the centre offset by [northPx] pixels toward the north and
/// [eastPx] pixels toward the east. Positive values therefore move the
/// viewport in the named direction.
LatLng panCamera(
  LatLng center,
  double zoom, {
  double northPx = 0,
  double eastPx = 0,
}) {
  final mpp = _metresPerPixel(zoom, center.latitude);
  final metresPerDegreeLat = 111320.0;
  final cosLat = math.cos(center.latitude.clamp(-85.0, 85.0) * math.pi / 180.0);

  final lat = center.latitude + (northPx * mpp) / metresPerDegreeLat;
  var lon = center.longitude;
  if (cosLat.abs() > 1e-6) {
    lon = center.longitude + (eastPx * mpp) / (metresPerDegreeLat * cosLat);
  }

  return LatLng(
    lat.clamp(-85.0, 85.0).toDouble(),
    // Wrap longitude so repeatedly panning east/west stays in range rather
    // than drifting into absurd values that some tile providers reject.
    ((lon + 540) % 360) - 180,
  );
}

/// Wraps a map in a [Focus] node that translates D-pad keys into camera
/// moves.
///
/// Only handles keys while it (or a non-focusable part of the map subtree)
/// holds primary focus, so when focus has moved onto an overlay button or a
/// vehicle chip those get the arrows instead.
class TvMapDpad extends StatefulWidget {
  final MapController controller;
  final Widget child;

  /// Invoked when the user presses OK over the map — typically used to select
  /// the vehicle nearest the viewport centre and open its sheet.
  final VoidCallback? onSelect;

  /// Invoked on Home / the Menu key.
  final VoidCallback? onRecenter;

  /// Logical pixels moved per arrow press.
  final double panStep;

  /// Zoom levels per zoom key press.
  final double zoomStep;

  /// Give the map initial focus when the screen opens, so the arrows pan the
  /// map immediately instead of the first press going to some other widget.
  final bool autofocus;

  const TvMapDpad({
    super.key,
    required this.controller,
    required this.child,
    this.onSelect,
    this.onRecenter,
    this.panStep = 90,
    this.zoomStep = 1,
    this.autofocus = false,
  });

  @override
  State<TvMapDpad> createState() => _TvMapDpadState();
}

class _TvMapDpadState extends State<TvMapDpad> {
  final _node = FocusNode(debugLabel: 'TvMapDpad');
  bool _focused = false;

  @override
  void initState() {
    super.initState();
    _node.addListener(_onFocusChange);
  }

  @override
  void dispose() {
    _node.removeListener(_onFocusChange);
    _node.dispose();
    super.dispose();
  }

  void _onFocusChange() {
    if (mounted) setState(() => _focused = _node.hasPrimaryFocus);
  }

  void _pan(double north, double east) {
    final cam = widget.controller.camera;
    widget.controller.move(
      panCamera(cam.center, cam.zoom, northPx: north, eastPx: east),
      cam.zoom,
    );
  }

  void _zoom(double delta) {
    final cam = widget.controller.camera;
    // clamp() on a double returns num, and MapController.move wants a double.
    final next = (cam.zoom + delta)
        .clamp(cam.minZoom ?? 2, cam.maxZoom ?? 19)
        .toDouble();
    widget.controller.move(cam.center, next);
  }

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    if (!_node.hasFocus) return KeyEventResult.ignored;
    if (event is! KeyDownEvent && event is! KeyRepeatEvent) {
      return KeyEventResult.ignored;
    }

    switch (event.logicalKey) {
      case LogicalKeyboardKey.arrowUp:
        _pan(widget.panStep, 0);
        return KeyEventResult.handled;
      case LogicalKeyboardKey.arrowDown:
        _pan(-widget.panStep, 0);
        return KeyEventResult.handled;
      case LogicalKeyboardKey.arrowLeft:
        _pan(0, -widget.panStep);
        return KeyEventResult.handled;
      case LogicalKeyboardKey.arrowRight:
        _pan(0, widget.panStep);
        return KeyEventResult.handled;
      case LogicalKeyboardKey.equal:
      case LogicalKeyboardKey.add:
      case LogicalKeyboardKey.pageUp:
        _zoom(widget.zoomStep);
        return KeyEventResult.handled;
      case LogicalKeyboardKey.minus:
      case LogicalKeyboardKey.pageDown:
        _zoom(-widget.zoomStep);
        return KeyEventResult.handled;
      case LogicalKeyboardKey.home:
        widget.onRecenter?.call();
        return KeyEventResult.handled;
      case LogicalKeyboardKey.enter:
      case LogicalKeyboardKey.numpadEnter:
      case LogicalKeyboardKey.select:
        // Handled by TvFocusable's ring logic too, but the map owns OK while
        // it has focus.
        widget.onSelect?.call();
        return KeyEventResult.handled;
      default:
        return KeyEventResult.ignored;
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!TvPlatform.isTv) return widget.child;

    return Focus(
      focusNode: _node,
      canRequestFocus: true,
      autofocus: widget.autofocus,
      onKeyEvent: _onKey,
      child: Stack(children: [
        widget.child,
        // Show a subtle border when the map itself owns focus so the user can
        // tell that the arrows will pan the map rather than scroll a list
        // sitting behind it.
        if (_focused)
          const Positioned.fill(
            child: IgnorePointer(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  border: Border.fromBorderSide(
                    BorderSide(color: Color(0x551769FF), width: 2),
                  ),
                ),
              ),
            ),
          ),
      ]),
    );
  }
}