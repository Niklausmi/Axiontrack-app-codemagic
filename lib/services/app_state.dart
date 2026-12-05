// lib/services/app_state.dart — v6 (Clean Light Mode Setup + Sticky Session Fix)
import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart' show ThemeMode;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:local_auth/local_auth.dart';
import '../models/api_models.dart';
import '../utils/tv.dart';
import 'api_service.dart';
import 'push_notification_service.dart';
import 'secure_store.dart';
import 'app_update_checker.dart';

/// Event types whose push channel is OFF by default. Mirrors the backend's
/// `pushDefaults.js` DEFAULT_PUSH_OFF so a fresh install matches the server:
/// online/offline transitions are far too chatty to notify on by default,
/// while every other event type is ON. This is a *default*, not a lock — the
/// Settings toggles (and the server's per-user `user_event_prefs`) can flip
/// any event either way.
const _defaultPushOff = <String>{'deviceOnline', 'deviceOffline'};

/// Every event type the engine can emit — the set Settings seeds a toggle for,
/// so each one is individually mute-able (design §5.3 "Coverage gap": types
/// missing here could not be muted at all). Mirrors the union of the server's
/// label maps in `pushMessage.js` (EVENT_LABELS + ENGINE_LABELS).
const _eventTypes = <String>{
  'deviceOverspeed', 'geofenceEnter', 'geofenceExit', 'ignitionOn', 'ignitionOff',
  'deviceOnline', 'deviceOffline', 'alarm', 'deviceStopped', 'deviceMoving',
  'deviceInactive', 'hardBraking', 'hardAcceleration', 'hardCornering',
  'lowBattery', 'powerCut', 'maintenance', 'powerTamper', 'idleStart', 'idleEnd',
  'excessIdleStart', 'excessIdleEnd', 'weakSignal', 'lowExternalVoltage',
  'tripStart', 'tripEnd',
};

class AppState extends ChangeNotifier {
  /// Builds the [ApiService] used to reach the backend. Injectable so the
  /// auto-login flow can be driven in tests without a live server; production
  /// always uses [_defaultApiFactory].
  final ApiService Function({
    required String serverUrl,
    required String email,
    required String password,
    String? token,
  }) _apiFactory;

  ApiService? _service;
  AuthSession? session;
  List<Device> devices = [];
  Map<int, Position> positions = {};
  List<AppEvent> events = [];
  List<Geofence> geofences = [];
  Map<String, EventPref> eventPrefs = {};
  bool isLoading = false;
  bool wsConnected = false;
  String? error;

  /// Set when the server rejects the stored token *after* a successful login
  /// (i.e. it expired mid-session). The app has no usable session any more and
  /// has to send the user back to the login screen.
  ///
  /// This used to go completely unnoticed: the 401 was caught into `error`,
  /// but `error` is only rendered by LoginScreen, so a user whose token expired
  /// while they were on the dashboard just watched a frozen fleet, with the
  /// 10s timer retrying a dead token forever and no way back except hunting for
  /// the logout button in Settings.
  bool sessionExpired = false;

  // ── Auto-refresh ──
  // One timer owned by AppState drives all periodic REST re-fetching. Each
  // open screen used to run its own Timer.periodic all calling refresh(),
  // so the moment home's IndexedStack kept MapScreen alive next to the home
  // shell, several independent full re-fetches of the same endpoints fired
  // in the same window — duplicating requests and racing isLoading /
  // lastRefreshed. The WebSocket pushes position updates live; this timer
  // is the catch-up/fallback for whatever the WS doesn't cover.
  Timer? _refreshTimer;
  bool _refreshing = false;

  void _startAutoRefresh() {
    _refreshTimer?.cancel();
    _refreshTimer = Timer.periodic(const Duration(seconds: 10), (_) => refresh());
  }

  void _stopAutoRefresh() {
    _refreshTimer?.cancel();
    _refreshTimer = null;
  }

  @override
  void dispose() {
    _stopAutoRefresh();
    super.dispose();
  }

  // ── Appearance ──
  ThemeMode themeMode = ThemeMode.system;

  // ── Remember me / saved email ──
  bool rememberMe = true;
  String? savedEmail;

  // ── Biometric login ──
  final LocalAuthentication _localAuth = LocalAuthentication();
  bool biometricEnabled = false;
  bool biometricAvailable = false; // hardware+enrollment support, set on init

  static ApiService _defaultApiFactory({
    required String serverUrl,
    required String email,
    required String password,
    String? token,
  }) =>
      ApiService(serverUrl: serverUrl, email: email, password: password, token: token);

  AppState({
    ApiService Function({
      required String serverUrl,
      required String email,
      required String password,
      String? token,
    })? apiFactory,
  }) : _apiFactory = apiFactory ?? _defaultApiFactory {
    ready = Future.wait([
      _loadThemeMode(),
      _loadRememberMe(),
      _loadBiometricSetting(),
      _loadTvMode(),
      _checkBiometricAvailability(),
      // Move any token written by a pre-SecureStore build out of plaintext
      // prefs. Runs before tryAutoLogin() reads the token at startup.
      SecureStore.migrateLegacyToken(),
    ]);
  }

  // ── Android TV ──
  /// True when the TV layout (D-pad navigation, on-screen keyboard, larger
  /// type) should be used. Normally driven by the leanback probe run in
  /// main(), but overridable from Settings — useful for previewing the TV UI
  /// on a phone, or for boxes that under-report `android.software.leanback`.
  bool get tvMode => TvPlatform.isTv;

  /// Applies a stored manual TV-mode choice. Absent the pref we leave
  /// detection in charge.
  Future<void> _loadTvMode() async {
    final prefs = await SharedPreferences.getInstance();
    if (prefs.containsKey('tvMode')) {
      TvPlatform.override(prefs.getBool('tvMode'));
    }
    notifyListeners();
  }

  /// Persists the TV-mode choice. Pass null to return to auto-detection.
  Future<void> setTvMode(bool? value) async {
    TvPlatform.override(value);
    final prefs = await SharedPreferences.getInstance();
    if (value == null) {
      await prefs.remove('tvMode');
    } else {
      await prefs.setBool('tvMode', value);
    }
    notifyListeners();
  }

  /// Resolves once the persisted prefs above (theme, remember-me, saved
  /// email, biometric toggle/availability) have finished loading. Await
  /// this before reading any of them at startup — their loads are async
  /// and not otherwise guaranteed to have completed yet.
  late final Future<void> ready;

  Future<void> _loadThemeMode() async {
    final prefs = await SharedPreferences.getInstance();
    final saved = prefs.getString('themeMode');
    themeMode = switch (saved) {
      'light' => ThemeMode.light,
      'dark'  => ThemeMode.dark,
      _       => ThemeMode.system,
    };
    notifyListeners();
  }

  Future<void> setThemeMode(ThemeMode mode) async {
    themeMode = mode;
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('themeMode', switch (mode) {
      ThemeMode.light => 'light',
      ThemeMode.dark  => 'dark',
      ThemeMode.system => 'system',
    });
  }

  Future<void> _loadRememberMe() async {
    final prefs = await SharedPreferences.getInstance();
    // Default true — matches the app's existing always-persist-token
    // behavior unless the person explicitly opts out on the login screen.
    rememberMe = prefs.getBool('rememberMe') ?? true;
    savedEmail = prefs.getString('savedEmail');
    notifyListeners();
  }

  /// Single owner of the "remember me" decision.
  ///
  /// Turning it OFF must clear the stored session from *both* stores. The old
  /// Settings-screen implementation removed only the plaintext prefs keys, so
  /// the token stayed in the Keystore and the app silently auto-logged-in
  /// again on the next launch - the switch did nothing visible.
  ///
  /// Turning it ON while already logged in simply persists the flag; the
  /// current token is written to the secure store at that point so a restart
  /// can resume the session.
  Future<void> setRememberMe(bool value) async {
    rememberMe = value;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('rememberMe', value);

    if (!value) {
      await prefs.remove('server');
      await prefs.remove('savedEmail');
      await SecureStore.deleteToken();
      await SecureStore.deleteCredentials();
      savedEmail = null;
    } else if (session != null && _service != null) {
      await prefs.setString('server', _service!.serverUrl);
      await SecureStore.writeToken(_service!.token ?? '');
      // Preserve credentials so silent re-login works after expiry.
      await SecureStore.writeCredentials(session!.email, _service!.password);
      if (session!.email.isNotEmpty) {
        savedEmail = session!.email;
        await prefs.setString('savedEmail', session!.email);
      }
    }
    notifyListeners();
  }

  Future<void> _checkBiometricAvailability() async {
    try {
      final canCheck = await _localAuth.canCheckBiometrics;
      final isSupported = await _localAuth.isDeviceSupported();
      final enrolled = await _localAuth.getAvailableBiometrics();
      biometricAvailable = canCheck && isSupported && enrolled.isNotEmpty;
    } catch (_) {
      biometricAvailable = false;
    }
    notifyListeners();
  }

  Future<void> _loadBiometricSetting() async {
    final prefs = await SharedPreferences.getInstance();
    biometricEnabled = prefs.getBool('biometricEnabled') ?? false;
    notifyListeners();
  }

  Future<void> setBiometricEnabled(bool enabled) async {
    // Require a fresh successful scan before turning it ON, so a person
    // can't lock themselves out with biometrics that don't actually work.
    if (enabled) {
      final ok = await authenticateWithBiometrics(
        reason: 'Confirm it\'s you to enable biometric login');
      if (!ok) return;
    }
    biometricEnabled = enabled;
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('biometricEnabled', enabled);
  }

  /// Called after successful login to offer biometric setup.
  /// Uses a microtask to avoid blocking the login flow.
  void _promptEnableBiometric() {
    Future.microtask(() async {
      // This will be handled by the LoginScreen showing a snackbar/dialog
      // We just set a flag that the UI can check
      _shouldPromptBiometricSetup = true;
      notifyListeners();
    });
  }

  bool _shouldPromptBiometricSetup = false;

  /// Public getter for UI to check if biometric setup prompt should be shown.
  bool get shouldPromptBiometricSetup => _shouldPromptBiometricSetup;

  /// Call this after showing the biometric setup prompt to reset the flag.
  void dismissBiometricSetupPrompt() {
    if (_shouldPromptBiometricSetup) {
      _shouldPromptBiometricSetup = false;
      notifyListeners();
    }
  }

  /// Prompts Face ID / fingerprint. Returns true on success. Returns false
  /// (never throws) on cancellation, lockout, or any platform error, so
  /// callers can always just fall back to the password screen.
  Future<bool> authenticateWithBiometrics({String? reason}) async {
    try {
      return await _localAuth.authenticate(
        localizedReason: reason ?? 'Authenticate to access Axion Track',
        options: const AuthenticationOptions(
          stickyAuth: true,
          biometricOnly: true,
        ),
      );
    } catch (_) {
      return false;
    }
  }

  String? get serverUrl => _service?.serverUrl;

  // Expose last refresh time so screens can show "updated X ago"
  DateTime? lastRefreshed;

  bool get isLoggedIn => session != null && _service != null;
  ApiService? get service => _service;

  // ── Login ──
  Future<void> login({
    required String serverUrl,
    required String email,
    required String password,
    bool? remember,
  }) async {
    isLoading = true;
    error = null;
    notifyListeners();
    try {
      // Trim trailing slash before storing
      final url = serverUrl.trim().replaceAll(RegExp(r'/$'), '');
      final svc = _apiFactory(serverUrl: url, email: email.trim(), password: password);
      final sess = await svc.login();

      if (remember != null) {
        rememberMe = remember;
      }

      // Remember Me keeps BOTH the JWT (keystore) and the email/password
      // (keystore — never plaintext prefs) so the next launch can resume the
      // session. Both halves matter: on its own the token dies with the JWT's
      // lifetime and the user gets asked for a password again.
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool('rememberMe', rememberMe);
      if (rememberMe) {
        await prefs.setString('server', url);
        await SecureStore.writeToken(svc.token ?? '');
        await SecureStore.writeCredentials(email.trim(), password);
        await prefs.setString('savedEmail', email.trim());
        savedEmail = email.trim();
      } else {
        // Explicit opt-out: this device shouldn't auto-login next launch.
        await prefs.remove('server');
        await SecureStore.deleteToken();
        await SecureStore.deleteCredentials();
        await prefs.remove('savedEmail');
        savedEmail = null;
      }

      await _activateSession(svc, sess);

      // Tell the user when a newer build is on the Play Store. Fire-and-
      // forget: it only works on Play-installed builds and silently no-ops
      // everywhere else, so it must never gate the login flow.
      unawaited(AppUpdateChecker().promptIfUpdateAvailable(context: null));

      // Offer to enable biometric login if available and not already enabled
      // This runs after successful login so the user can secure future auto-logins
      if (rememberMe && biometricAvailable && !biometricEnabled) {
        _promptEnableBiometric();
      }
    } catch (e) {
      // Strip verbose exception prefix
      error = e.toString().replaceAll('Exception: ', '');
    }
    isLoading = false;
    notifyListeners();
  }

  // ── Auto-login ──
  // Restores a session without asking for a password, using, in order:
  //
  //   1. the stored JWT, re-validated with GET /auth/me; then
  //   2. the email/password saved by "Remember me", but only when the token is
  //      missing or the server has actually rejected it.
  //
  // Step 2 is what keeps a user signed in past the JWT's lifetime. It used to
  // be reachable only from the "token rejected" branch, so the moment a token
  // expired while the app was open — _handleSessionExpiry() deletes it — the
  // next cold start found no token, gave up immediately, and asked for a
  // password even though a perfectly good one was on disk.
  Future<bool> tryAutoLogin() async {
    final prefs  = await SharedPreferences.getInstance();
    final server = prefs.getString('server');
    if (server == null || server.isEmpty) return false;

    final token = await SecureStore.readToken();
    if (token != null && token.isNotEmpty) {
      try {
        final svc  = _apiFactory(serverUrl: server, email: '', password: '', token: token);
        final sess = await svc.resumeSession(token);
        await _activateSession(svc, sess);
        return true;
      } on ApiAuthException catch (_) {
        // The token is dead (expired/revoked). Don't stop here: fall through
        // and trade the saved credentials for a fresh one.
      } catch (_) {
        // Anything else (no network yet at cold start, DNS not ready, request
        // timeout, server briefly unreachable) is NOT proof the token is bad.
        // Keep it and let the next launch retry. Deleting it here is what made
        // the app look like it "logs out" on every flaky cold start.
        return false;
      }
    }

    return _reauthenticateWithStoredCredentials(server);
  }

  /// Re-establishes a session by re-sending the email/password saved at login
  /// time (only ever stored when "Remember me" was on). Never throws; returns
  /// true once a live session is wired into [AppState].
  Future<bool> _reauthenticateWithStoredCredentials(String server) async {
    final creds    = await SecureStore.readCredentials();
    final email    = creds?['email'];
    final password = creds?['password'];

    if (email == null || password == null || email.isEmpty || password.isEmpty) {
      // Nothing to sign in with (Remember Me was off, or credentials were
      // never stored). Drop any dead token so the next launch doesn't spend a
      // round trip on a token the server already refuses.
      await SecureStore.deleteToken();
      return false;
    }

    try {
      final svc  = _apiFactory(serverUrl: server, email: email, password: password);
      final sess = await svc.login();

      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('server', server);
      await SecureStore.writeToken(svc.token ?? '');
      await SecureStore.writeCredentials(email, password);
      if (sess.email.isNotEmpty) {
        await prefs.setString('savedEmail', sess.email);
        savedEmail = sess.email;
      }

      await _activateSession(svc, sess);
      return true;
    } on ApiAuthException catch (_) {
      // The saved password is genuinely wrong or revoked. Forget it so we stop
      // retrying on every launch; the login screen is the honest answer.
      await SecureStore.deleteToken();
      await SecureStore.deleteCredentials();
      return false;
    } catch (_) {
      // Network trouble. Keep the credentials and the token for a later
      // attempt — a cold start on a bad connection must not sign anyone out.
      return false;
    }
  }

  /// Wires a freshly-authenticated [svc]/[sess] into the app: event prefs, WS
  /// callbacks, the first data load, push setup, the live socket and the
  /// refresh timer. Shared by login() and both auto-login paths so the three
  /// cannot drift apart.
  Future<void> _activateSession(ApiService svc, AuthSession sess) async {
    _service = svc;
    session  = sess;
    await _loadEventPrefs();
    _setupWsCallbacks();
    await _loadInitialData();
    await _setupPushNotifications();
    svc.connectWebSocket();
    _startAutoRefresh();
    notifyListeners();
  }

  // Push setup: requests notification permission, wires up the
  // foreground/background handlers, registers this phone's FCM token with the
  // server, and reconciles the per-event toggles with the account's stored
  // preferences.
  /// Home tab the shell should show after a notification is tapped — set by
  /// [handlePushNavigation], consumed (and cleared) by HomeScreen.
  ///
  /// Held here rather than navigated directly because the tap can arrive
  /// before HomeScreen exists: a cold start from a killed app reaches us while
  /// the shell is still on the splash route, so there is no widget listening
  /// yet. Keeping the request until someone takes it makes that ordering
  /// irrelevant.
  int? requestedHomeTab;

  /// Called when the user taps a push notification — whether that re-opened a
  /// backgrounded app or cold-started a killed one.
  ///
  /// The Alerts screen is a tab body of HomeScreen rather than a standalone
  /// route, so there is nothing to push() — we ask the shell to switch to the
  /// Alerts tab instead. [data] is only logged for now; folding its deviceId
  /// into AlertsScreen's vehicle filter would need that widget to accept an
  /// initial-device parameter.
  void handlePushNavigation(Map<String, dynamic> data) {
    debugPrint('[push] notification tapped: $data');
    requestedHomeTab = homeTabAlerts;
    notifyListeners();
  }

  /// Atomically takes the pending tab request, returning null if there is
  /// none.
  ///
  /// HomeScreen calls this from a listener, so it deliberately does NOT
  /// notifyListeners — that would re-enter the very listener taking the value.
  int? takeRequestedHomeTab() {
    final tab = requestedHomeTab;
    requestedHomeTab = null;
    return tab;
  }

  /// Index of the Alerts tab within HomeScreen's bottom nav:
  /// 0=Dashboard, 1=Vehicles, 2=Map, 3=Alerts, 4=Settings.
  static const int homeTabAlerts = 3;

  Future<void> _setupPushNotifications() async {
    if (_service == null || session == null) return;
    final pushService = PushNotificationService();
    // shouldPush mirrors the per-event "Push Notifications" toggles in
    // Settings, so an event the user muted never raises a foreground banner.
    await pushService.initialize(
      shouldPush: (type) => eventPrefs[type]?.pushEnabled ?? true,
      onTap: handlePushNavigation,
    );

    // Register this phone with the server so it can address pushes to it.
    final token = await pushService.getToken();
    if (token != null) {
      try {
        await _service!.registerPushToken(token);
      } catch (e) {
        debugPrint('[push] register failed: $e');
      }
    }

    // FCM can rotate the token at any time; without re-registering, pushes
    // silently stop for this device.
    pushService.listenTokenRefresh((newToken) async {
      try {
        await _service?.registerPushToken(newToken);
      } catch (e) {
        debugPrint('[push] re-register failed: $e');
      }
    });

    // Reconcile this device's toggles with the account's server-side copy in
    // the background — local prefs are already loaded, so login doesn't wait
    // on the round-trip.
    unawaited(_syncPushPreferences());
  }

  // The server keeps per-user push toggles in `user_event_prefs`, the shared
  // source of truth across devices. On login: if the account already has rows,
  // the server wins; if it has none (fresh account), this phone seeds the
  // server from the local toggles. Best-effort — never let it break login.
  Future<void> _syncPushPreferences() async {
    if (_service == null) return;
    try {
      final serverPrefs = await _service!.getNotificationPrefs();
      if (serverPrefs.isEmpty) {
        await _pushPrefsToServer();
        return;
      }
      var changed = false;
      serverPrefs.forEach((type, value) {
        if (value is! Map) return;
        final push = value['pushEnabled'];
        if (push is bool) {
          eventPrefs.putIfAbsent(type, () => EventPref());
          if (eventPrefs[type]!.pushEnabled != push) {
            eventPrefs[type]!.pushEnabled = push;
            changed = true;
          }
        }
      });
      if (changed) {
        await _persistEventPrefs();
        notifyListeners();
      }
    } catch (e) {
      debugPrint('[push] prefs sync failed: $e');
    }
  }

  // Push the whole local toggle set to the server (used to seed a fresh
  // account's `user_event_prefs`).
  Future<void> _pushPrefsToServer() async {
    if (_service == null) return;
    final payload = <String, dynamic>{
      for (final e in eventPrefs.entries)
        e.key: {'pushEnabled': e.value.pushEnabled},
    };
    await _service!.putNotificationPrefs(payload);
  }

  Future<void> _persistEventPrefs() async {
    final prefs = await SharedPreferences.getInstance();
    final mapped = eventPrefs.map((key, value) => MapEntry(key, value.toJson()));
    await prefs.setString('eventPrefs', jsonEncode(mapped));
  }

  // ── Logout ──
  Future<void> logout() async {
    _stopAutoRefresh();
    // Detach this phone from the account before its token goes away, so a
    // signed-out device stops receiving that account's pushes. Best-effort —
    // a failure here must not block the sign-out.
    try {
      final token = await PushNotificationService.getStoredToken();
      if (token != null) await _service?.unregisterPushToken(token);
    } catch (e) {
      debugPrint('[push] unregister failed: $e');
    }
    await PushNotificationService.deleteToken();
    _service?.logout();
    _service?.dispose();
    _service = null;
    session = null;
    devices = [];
    positions = {};
    events = [];
    wsConnected = false;
    lastRefreshed = null;
    final prefs = await SharedPreferences.getInstance();
    // Only clear the session itself — preferences like theme, the saved
    // email, and the biometric-login toggle are convenience settings, not
    // credentials, and there's no reason signing out should reset them.
    await prefs.remove('server');
    await SecureStore.deleteToken();
    await SecureStore.deleteCredentials();
    notifyListeners();
  }

  // ── Load data ──
  Future<void> _loadInitialData() async {
    if (_service == null) return;
    isLoading = true;
    notifyListeners();
    try {
      final results = await Future.wait([
        _service!.getDevices(),
        _service!.getPositions(),
      ]);
      devices = results[0] as List<Device>;
      final pos = results[1] as List<Position>;
      final posMap = <int, Position>{};
      for (final p in pos) {
        // Retain previous ignition state if missing in new packet
        final oldPos = positions[p.deviceId];
        if (oldPos != null && p.ignition == null && oldPos.ignition != null) {
          p.attributes['ignition'] = oldPos.ignition;
        }
        posMap[p.deviceId] = p;
      }
      positions = posMap;

      // Load today's events in parallel, don't block if fails
      if (devices.isNotEmpty) {
        final now = DateTime.now();
        final from = DateTime(now.year, now.month, now.day);
        try {
          final evs = await _service!.getEvents(
            from: from, to: now,
            deviceIds: devices.map((d) => d.id).toList(),
          );
          evs.sort((a, b) {
            final ta = a.serverTime ?? a.eventTime ?? DateTime(0);
            final tb = b.serverTime ?? b.eventTime ?? DateTime(0);
            return tb.compareTo(ta);
          });
          // Preserve read flags across refreshes: the server re-fetches
          // events with read=false, so without carrying forward the flags
          // of the events we already have, every auto-refresh would reset
          // every alert to unread and the badge/Unread tab would peel back
          // to full counts within seconds of being cleared.
          final readBefore = {for (final e in events) e.id: e.read};
          for (final e in evs) {
            if (readBefore[e.id] == true) e.read = true;
          }
          events = evs;
        } catch (_) {}
      }
      // Geofences — non-blocking, don't fail the whole refresh if unsupported
      try {
        geofences = await _service!.getGeofences();
      } catch (_) {}
      lastRefreshed = DateTime.now();
      error = null;
    } on ApiAuthException catch (e) {
      // The token stopped working while we were already signed in. Surfaced
      // separately from a generic error so the UI can force a re-login
      // instead of showing a stale dashboard forever.
      _handleSessionExpiry(e.message);
    } catch (e) {
      error = e.toString().replaceAll('Exception: ', '');
    }
    isLoading = false;
    notifyListeners();
  }

  /// Tears the session down after the server rejected our token mid-flight and
  /// flags [sessionExpired] so the app shell can route back to login.
  void _handleSessionExpiry(String message) {
    if (sessionExpired) return; // already handled; don't loop

    sessionExpired = true;
    error = message;
    _stopAutoRefresh();
    _service?.logout();
    _service?.dispose();
    _service = null;
    session = null;
    devices = [];
    positions = {};
    events = [];
    wsConnected = false;
    // Delete the dead token from both stores. It is provably invalid (the
    // server said so), so keeping it would only make every future launch
    // burn a round trip before failing.
    unawaited(SecureStore.deleteToken());
    notifyListeners();
  }

  /// Called by the app shell once it has navigated away, so the flag doesn't
  /// immediately re-trigger the redirect on the next rebuild.
  void acknowledgeSessionExpiry() {
    if (!sessionExpired) return;
    sessionExpired = false;
    notifyListeners();
  }

  // Non-re-entrant: if a refresh is still in flight, a second call returns
// immediately instead of piling another concurrent request on top. Without
// this guard, a slow network run could overlap with the next timer tick
// (and, before consolidation, with the other screens' timers).
Future<void> refresh() {
  if (_refreshing) return Future.value();
  _refreshing = true;
  return _loadInitialData().whenComplete(() => _refreshing = false);
}

  // Public method so Settings screen can re-trigger push registration
  Future<void> setupPushNotificationsPublic() => _setupPushNotifications();

  // ── Event Prefs ──
  Future<void> _loadEventPrefs() async {
    final prefs = await SharedPreferences.getInstance();
    final String? prefsJson = prefs.getString('eventPrefs');
    
    // Seed every emitted type (see `_eventTypes`) so each is mute-able in
    // Settings, then apply the per-type push default.
    eventPrefs = {};
    for (final key in _eventTypes) {
      // Default the chatty events to push-OFF (see _defaultPushOff); every
      // other event type defaults to ON.
      eventPrefs[key] = EventPref(pushEnabled: !_defaultPushOff.contains(key));
    }

    if (prefsJson != null) {
      try {
        final decoded = jsonDecode(prefsJson) as Map<String, dynamic>;
        for (final entry in decoded.entries) {
          eventPrefs[entry.key] = EventPref.fromJson(entry.value);
        }
      } catch (_) {}
    }
    notifyListeners();
  }

  Future<void> setEventPref(String type, {bool? showInApp, bool? pushEnabled}) async {
    if (!eventPrefs.containsKey(type)) {
      eventPrefs[type] = EventPref(pushEnabled: !_defaultPushOff.contains(type));
    }
    if (showInApp != null) eventPrefs[type]!.showInApp = showInApp;
    if (pushEnabled != null) eventPrefs[type]!.pushEnabled = pushEnabled;
    notifyListeners();

    await _persistEventPrefs();

    // Mirror a push toggle to the server so the mute also applies while the
    // app is closed — that server-side copy is the only one consulted then.
    if (pushEnabled != null) {
      try {
        await _service?.putNotificationPrefs({
          type: {'pushEnabled': pushEnabled},
        });
      } catch (e) {
        debugPrint('[push] pref sync failed: $e');
      }
    }
  }

  // ── WS callbacks ──
  void _setupWsCallbacks() {
    _service!.onDevicesUpdate = (updated) {
      final map = {for (var d in devices) d.id: d};
      for (final incoming in updated) {
        final old = map[incoming.id];
        if (old == null) {
          map[incoming.id] = incoming;
          continue;
        }
        // A WebSocket "devices" push can be a lightweight/partial record —
        // e.g. just a status change — that omits static profile fields like
        // name/uniqueId/model. Device.fromJson then falls back to
        // placeholders ('Unknown', '') for those missing fields, and a
        // naive full replace here would flash the plate number to
        // "Unknown" until the next full REST refresh corrects it. Retain
        // the previously known value for any field that looks like a
        // missing-data placeholder rather than blindly overwriting a real
        // value with one. `status` is deliberately NOT protected this way —
        // it's a field genuinely expected to change, and the change in
        // status is very likely the whole reason for the push.
        map[incoming.id] = Device(
          id: incoming.id,
          name: (incoming.name.isEmpty || incoming.name == 'Unknown') ? old.name : incoming.name,
          uniqueId: incoming.uniqueId.isEmpty ? old.uniqueId : incoming.uniqueId,
          status: incoming.status,
          lastUpdate: incoming.lastUpdate ?? old.lastUpdate,
          groupId: incoming.groupId ?? old.groupId,
          phone: incoming.phone ?? old.phone,
          model: incoming.model ?? old.model,
          contact: incoming.contact ?? old.contact,
          category: incoming.category ?? old.category,
          attributes: incoming.attributes.isEmpty ? old.attributes : incoming.attributes,
        );
      }
      devices = map.values.toList();
      lastRefreshed = DateTime.now();
      notifyListeners();
    };
    _service!.onPositionsUpdate = (updated) {
      for (final p in updated) {
        // Retain previous ignition state if missing in new packet
        final oldPos = positions[p.deviceId];
        if (oldPos != null && p.ignition == null && oldPos.ignition != null) {
          p.attributes['ignition'] = oldPos.ignition;
        }
        positions[p.deviceId] = p;
      }
      lastRefreshed = DateTime.now();
      notifyListeners();
    };
    _service!.onEventsUpdate = (newEvents) {
      // Cap at 500, de-duplicate by id
      final existing = {for (var e in events) e.id: e};
      for (final e in newEvents) {
        existing[e.id] = e;
      }
      final list = existing.values.toList()
        ..sort((a, b) {
          final ta = a.serverTime ?? DateTime(0);
          final tb = b.serverTime ?? DateTime(0);
          return tb.compareTo(ta);
        });
      events = list.take(500).toList();
      notifyListeners();
    };
    _service!.onWsConnectionChange = (connected) {
      wsConnected = connected;
      notifyListeners();
    };
  }

  // ── Read state handlers ──
  void markRead(int eventId) {
    final index = events.indexWhere((e) => e.id == eventId);
    if (index != -1) {
      events[index].read = true;
      notifyListeners();
    }
  }

  void markAllRead() {
    bool changed = false;
    for (var event in events) {
      if (!event.read) {
        event.read = true;
        changed = true;
      }
    }
    if (changed) {
      notifyListeners();
    }
  }

  // ── Computed helpers ──
  Position? posFor(int deviceId) => positions[deviceId];

  DeviceStatus statusFor(Device d) => computeStatus(d, posFor(d.id));

  Map<DeviceStatus, int> get statusCounts {
    final counts = <DeviceStatus, int>{};
    for (final d in devices) {
      final s = statusFor(d);
      counts[s] = (counts[s] ?? 0) + 1;
    }
    return counts;
  }

  int get criticalEventCount =>
      events.where((e) => ['alarm', 'deviceOffline'].contains(e.type)).length;

  /// Count of events not yet marked read — powers the Alerts tab badge and
  /// the Unread tab. Distinct from `events.length` so marking alerts read
  /// actually clears the badge instead of it always showing the full count.
  int get unreadEventCount => events.where((e) => !e.read).length;

  int get overspeedToday =>
      events.where((e) => e.type == 'deviceOverspeed').length;
}