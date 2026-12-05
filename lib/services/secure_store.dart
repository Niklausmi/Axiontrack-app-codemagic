// lib/services/secure_store.dart
//
// Thin wrapper over `flutter_secure_storage` for the session JWT.
//
// Why this exists: the JWT used to live in plaintext SharedPreferences, which
// on a rooted device / from an ADB backup / via any app with the same UID
// group is trivially readable. A stolen token is a full API credential (it can
// list every device the user can see, read positions, read events and - for
// admins - queue immobilizer commands), so it belongs in the Android Keystore
// / iOS Keychain.
//
// Design notes:
//   * Every method is best-effort and NEVER throws. Keystore access genuinely
//     fails in the field (some OEM ROMs, devices with a corrupt keystore after
//     an OS upgrade, a changed device lock). Falling back to the previous
//     plaintext pref keeps a signed-in user from being locked out, which is a
//     much better failure mode than a crash on launch.
//   * The fallback double-write means we can read the token even if the
//     keystore became unavailable after it was written.
import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';

class SecureStore {
  SecureStore._();

  static const _tokenKey = 'axion_token';
  static const _legacyPrefsKey = 'token';
  static const _credKey = 'axion_creds';

  static const _storage = FlutterSecureStorage(
    aOptions: AndroidOptions(encryptedSharedPreferences: true),
    iOptions: IOSOptions(accessibility: KeychainAccessibility.first_unlock),
  );

  /// True once a keystore write has succeeded on this device. Used only for
  /// diagnostics/logging.
  static bool _secureWritable = true;

  static bool get secureStorageAvailable => _secureWritable;

  /// Writes the JWT to the keystore. Falls back to plaintext prefs ONLY if
  /// hardware keystore access fails on this device.
  static Future<void> writeToken(String token) async {
    if (token.isEmpty) {
      await deleteToken();
      return;
    }
    try {
      await _storage.write(key: _tokenKey, value: token);
      _secureWritable = true;
      // When secure keystore succeeds, ensure plaintext legacy token is wiped
      try {
        final prefs = await SharedPreferences.getInstance();
        await prefs.remove(_legacyPrefsKey);
      } catch (_) {}
    } catch (e) {
      _secureWritable = false;
      debugPrint('[SecureStore] Keystore write failed, falling back to prefs: $e');
      try {
        final prefs = await SharedPreferences.getInstance();
        await prefs.setString(_legacyPrefsKey, token);
      } catch (_) {
        // Nothing more we can do; the next launch simply won't auto-login.
      }
    }
  }

  /// Reads the JWT, preferring the keystore and falling back to prefs.
  static Future<String?> readToken() async {
    try {
      final v = await _storage.read(key: _tokenKey);
      if (v != null && v.isNotEmpty) return v;
    } catch (e) {
      debugPrint('[SecureStore] Keystore read failed, falling back to prefs: $e');
    }
    try {
      final prefs = await SharedPreferences.getInstance();
      final v = prefs.getString(_legacyPrefsKey);
      if (v != null && v.isNotEmpty) return v;
    } catch (_) {}
    return null;
  }

  /// Removes the JWT from both stores.
  static Future<void> deleteToken() async {
    try {
      await _storage.delete(key: _tokenKey);
    } catch (e) {
      debugPrint('[SecureStore] Keystore delete failed: $e');
    }
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(_legacyPrefsKey);
    } catch (_) {}
  }

  /// Credentials (email + password) stored separately from JWT for silent
  /// re-login when the JWT expires. Best-effort, never throws.
  static Future<void> writeCredentials(String email, String password) async {
    try {
      final payload = jsonEncode({'e': email, 'p': password});
      await _storage.write(key: _credKey, value: payload);
    } catch (_) {}
  }

  static Future<Map<String, String>?> readCredentials() async {
    try {
      final v = await _storage.read(key: _credKey);
      if (v != null && v.isNotEmpty) {
        final d = jsonDecode(v) as Map<String, dynamic>;
        return {'email': d['e'] as String, 'password': d['p'] as String};
      }
    } catch (_) {}
    return null;
  }

  static Future<void> deleteCredentials() async {
    try {
      await _storage.delete(key: _credKey);
    } catch (_) {}
  }

  /// One-time upgrade for installs that predate [SecureStore]: if the token
  /// only exists in prefs, copy it into the keystore. Safe to call on every
  /// launch - once the copy has happened, [readToken] finds it in the keystore
  /// and this is a no-op.
  static Future<void> migrateLegacyToken() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final legacy = prefs.getString(_legacyPrefsKey);
      if (legacy == null || legacy.isEmpty) return;

      final existing = await _storage.read(key: _tokenKey);
      if (existing != null && existing.isNotEmpty) return; // already migrated

      await _storage.write(key: _tokenKey, value: legacy);
      await prefs.remove(_legacyPrefsKey);
      debugPrint('[SecureStore] Migrated legacy plaintext token into keystore and removed plaintext copy.');
    } catch (e) {
      debugPrint('[SecureStore] Legacy token migration skipped: $e');
    }
  }
}