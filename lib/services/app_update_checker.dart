// lib/services/app_update_checker.dart
//
// In-app Play Store update prompt, backed by Play's own `AppUpdateManager`
// (via `in_app_update`) instead of scraping the store page.
//
// Constraints that shape this file:
//   * It ONLY works on a build that was installed from Google Play. On a
//     sideloaded APK, an emulator, an iOS device, or a Windows desktop build
//     the platform channel throws MissingPluginException. Every entry point is
//     therefore wrapped and silently no-ops.
//   * It must never block or break login. Callers should fire it and forget.
//   * `in_app_update` 4.x exposes static methods (no instance), and has no
//     `flexibleUpdate`/`immediateUpdate` availability constants - the split is
//     signalled by `flexibleUpdateAllowed` / `immediateUpdateAllowed`.
import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show MissingPluginException;
import 'package:in_app_update/in_app_update.dart';
import 'package:shared_preferences/shared_preferences.dart';

class AppUpdateChecker {
  static const _lastPromptedKey = 'lastPromptedUpdateVersion';

  /// Play's update service only exists on Android.
  static bool get _supported => defaultTargetPlatform == TargetPlatform.android;

  /// Returns the available update, or null when there is nothing to do
  /// (unsupported platform, plugin unavailable, no update available, or the
  /// user has already been prompted for this exact version code).
  Future<AppUpdateInfo?> checkForUpdate({bool markPrompted = true}) async {
    if (!_supported) return null;

    AppUpdateInfo info;
    try {
      info = await InAppUpdate.checkForUpdate();
    } on MissingPluginException {
      // Sideloaded / emulator / no Play Services.
      return null;
    } catch (e) {
      debugPrint('[Update] checkForUpdate failed: $e');
      return null;
    }

    if (info.updateAvailability != UpdateAvailability.updateAvailable) {
      return null;
    }

    if (markPrompted) {
      final version = info.availableVersionCode;
      if (version != null && await _alreadyPrompted(version)) return null;
      if (version != null) await _markPrompted(version);
    }
    return info;
  }

  Future<bool> _alreadyPrompted(int version) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final last = prefs.getInt(_lastPromptedKey);
      // `>=` so an update that reuses a version code never nags.
      return last != null && version <= last;
    } catch (_) {
      return false;
    }
  }

  Future<void> _markPrompted(int version) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setInt(_lastPromptedKey, version);
    } catch (_) {
      // If prefs are unavailable we prompt every launch - annoying, not fatal.
    }
  }

  /// Shows the "new version available" dialog when an update exists and the
  /// user hasn't already been told about this version code.
  ///
  /// Returns true if the dialog was shown. Never throws.
  ///
  /// `context` may be null to run the check without any UI (used right after
  /// login, before a route is guaranteed to be mounted). In that case a
  /// flexible update is started silently and left to install on next launch,
  /// rather than popping a dialog on top of the login transition.
  Future<bool> promptIfUpdateAvailable({BuildContext? context}) async {
    final info = await checkForUpdate();
    if (info == null) return false;

    // No mounted UI: take the low-friction path rather than blocking login.
    if (context == null || !context.mounted) {
      await _tryStartUpdate(info);
      return false;
    }

    try {
      final choice = await showDialog<_UpdateChoice>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Update available'),
          content: Text(
            info.flexibleUpdateAllowed
                ? 'A new version of Axion Track is ready to download.'
                : 'A new version of Axion Track is available and needs a '
                    'restart to install.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, _UpdateChoice.later),
              child: const Text('Later'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, _UpdateChoice.now),
              child: const Text('Update'),
            ),
          ],
        ),
      );

      if (choice == _UpdateChoice.now) {
        await _tryStartUpdate(info);
      } else if (!info.flexibleUpdateAllowed && info.immediateUpdateAllowed) {
        // Play only permits an immediate update for this build (e.g. the app
        // targets a version Play is blocking). Deferring would leave the user
        // on a build they can never install over, so force it.
        await _tryStartUpdate(info);
      }
    } catch (e) {
      debugPrint('[Update] prompt failed: $e');
    }
    return true;
  }

  /// Prefers a flexible update (downloads in the background, installs on the
  /// next launch) and falls back to an immediate one when Play requires it.
  Future<void> _tryStartUpdate(AppUpdateInfo info) async {
    try {
      if (info.flexibleUpdateAllowed) {
        final result = await InAppUpdate.startFlexibleUpdate();
        debugPrint('[Update] flexible update start: $result');
        return;
      }
      if (info.immediateUpdateAllowed) {
        final result = await InAppUpdate.performImmediateUpdate();
        debugPrint('[Update] immediate update start: $result');
      }
    } catch (e) {
      debugPrint('[Update] update start failed: $e');
    }
  }
}

enum _UpdateChoice { now, later }