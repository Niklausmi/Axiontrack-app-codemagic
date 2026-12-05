// lib/services/api_service.dart
//
// Client for the Axion Track backend (Node/Express, backend/src/routes/*.js
// + ws/server.js) — replaces the old Traccar REST/WebSocket client.
//
// Key differences from the old Traccar client:
//   - Auth is a stateless JWT bearer token (POST /api/auth/login), not a
//     session cookie / HTTP Basic auth. There's no server-side session to
//     "log out" of — logout just discards the local token.
//   - /devices/:id/commands (getCommands/sendCommand below) backs remote
//     immobilization — see vehicle_detail_screen.dart's Commands tab.
//     sendCommand always returns 202 (queued, not necessarily sent yet —
//     see backend/src/services/commandQueue.js) and is admin-only
//     server-side (a non-admin token gets a 403 -> ApiAuthException).
//   - No server-side push-token registration — the backend never sends FCM
//     messages, so there's nothing to sync a token to. Local/foreground
//     notification handling still lives in push_notification_service.dart.
//   - GET /api/reports/route doesn't exist; GET /api/positions/history
//     (getPositionHistory below) is the equivalent breadcrumb feed.
//     GET /api/reports/{summary,trips,stops,ignition-trips} back the
//     Reports tab (report_viewer_screen.dart) — see services/reports.js.
//     There's no fleet-wide/multi-vehicle report endpoint, so every
//     report here is scoped to one device at a time.
import 'dart:convert';
import 'dart:async';
import 'dart:math';
import 'dart:io' show SocketException;
import 'package:flutter/foundation.dart' show debugPrint;
import 'package:http/http.dart' as http;
import 'package:web_socket_channel/web_socket_channel.dart';
import '../models/api_models.dart';

/// Thrown specifically for 401/403 responses — an actually-invalid or
/// expired token/credentials. Distinct from network/timeout failures so
/// callers (notably [AppState.tryAutoLogin]) can tell "the token is bad,
/// discard it" apart from "the network was unreachable, keep the token and
/// just retry later."
class ApiAuthException implements Exception {
  final String message;
  ApiAuthException(this.message);
  @override
  String toString() => message;
}

/// Thrown for 400 responses — the request itself was rejected before
/// anything was created server-side (e.g. POST /devices/:id/commands with
/// an unknown `type`, or a command type not supported for the device's
/// protocol — see routes/devices.js and deviceCommands.js). Distinct from
/// [ApiAuthException] (bad credentials) and from a plain [Exception]
/// (network trouble) so callers can show "rejected: <reason>" rather than
/// a generic error, and know NOT to expect a row in command history for
/// it — a 400 never reaches commandsDb.create().
class ApiValidationException implements Exception {
  final String message;
  ApiValidationException(this.message);
  @override
  String toString() => message;
}

class ApiService {
  final String serverUrl;
  final String email;
  final String password;
  late final String _baseUrl;

  final http.Client _client = http.Client();

  // Set after a successful login()/resumeSession() call; every subsequent
  // request is authenticated with this bearer token.
  String? _token;

  WebSocketChannel? _wsChannel;
  StreamSubscription? _wsSub;
  Timer? _wsReconnectTimer;
  Timer? _pollTimer;               // Polling fallback when WS is down
  int _wsRetries = 0;
  bool _disposed = false;

  /// Set when the socket handshake is refused because the token is no longer
  /// valid. Blocks the reconnect loop - see _scheduleReconnect().
  bool _wsAuthFailed = false;

  final _random = Random();

  /// Surface for the WS refusing the token. AppState uses this to clear the
  /// dead session and bounce the user back to the login screen instead of
  /// leaving them on a dashboard that silently never updates again.
  Function(String message)? onAuthExpired;

  // Callbacks for live updates
  Function(List<Device>)? onDevicesUpdate;
  Function(List<Position>)? onPositionsUpdate;
  Function(List<AppEvent>)? onEventsUpdate;
  Function(bool)? onWsConnectionChange;

  ApiService({
    required this.serverUrl,
    required this.email,
    required this.password,
    String? token,
  }) : _token = token {
    _baseUrl = '${serverUrl.replaceAll(RegExp(r'/$'), '')}/api';
  }

  String? get token => _token;

  Map<String, String> get _headers => {
    if (_token != null) 'Authorization': 'Bearer $_token',
    'Accept': 'application/json',
    'Content-Type': 'application/json',
  };

  Future<dynamic> _request(String method, String path, {Map<String, dynamic>? body}) async {
    final uri = Uri.parse('$_baseUrl$path');
    http.Response res;
    final headers = _headers;

    try {
      switch (method) {
        case 'GET':
          res = await _client.get(uri, headers: headers).timeout(const Duration(seconds: 60));
          break;
        case 'POST':
          res = await _client.post(
            uri,
            headers: headers,
            body: body != null ? json.encode(body) : null,
          ).timeout(const Duration(seconds: 60));
          break;
        case 'PUT':
          res = await _client.put(
            uri,
            headers: headers,
            body: body != null ? json.encode(body) : null,
          ).timeout(const Duration(seconds: 60));
          break;
        case 'DELETE':
          // DELETE carries a body here (e.g. /notifications/register sends
          // { token }); http's delete() accepts one, so forward `body` the
          // same way POST/PUT do.
          res = await _client.delete(
            uri,
            headers: headers,
            body: body != null ? json.encode(body) : null,
          ).timeout(const Duration(seconds: 60));
          break;
        default:
          throw Exception('Unsupported method: $method');
      }
    } on TimeoutException {
      throw Exception('Connection timed out. The server is taking too long to respond.');
    } on SocketException catch (e) {
      throw Exception('Network error: $e');
    } on http.ClientException catch (e) {
      throw Exception('Network error: $e');
    } on Exception catch (e) {
      throw Exception('Network error: $e');
    }

    // 202 = Accepted — POST /devices/:id/commands returns this (queued,
    // not necessarily sent yet; see commandQueue.js), not 200/201. Treat
    // it as success like the others, not as an error.
    if (res.statusCode == 200 || res.statusCode == 201 || res.statusCode == 202) {
      if (res.body.isEmpty) return null;
      return json.decode(res.body);
    }
    if (res.statusCode == 204) return null;
    if (res.statusCode == 401) {
      _wsAuthFailed = true;
      throw ApiAuthException('Invalid credentials');
    }
    if (res.statusCode == 403) throw ApiAuthException('Access denied');
    if (res.statusCode == 404) throw Exception('Server not found. Check URL.');

    String message = 'Server error ${res.statusCode}';
    try {
      final decoded = json.decode(res.body);
      if (decoded is Map && decoded['error'] != null) message = decoded['error'].toString();
    } catch (_) {}

    // 400 = the server rejected the request outright (bad `type`, or a
    // command not supported for this device's protocol) — nothing was
    // queued. Surfaced separately from a generic Exception so callers can
    // show "rejected" rather than a vague error, and skip re-fetching
    // history for it (there's nothing new to fetch).
    if (res.statusCode == 400) throw ApiValidationException(message);
    throw Exception(message);
  }

  // ── Auth ──
  // POST /api/auth/login → { token, user: {...} }
  Future<AuthSession> login() async {
    final data = await _request('POST', '/auth/login', body: {'email': email, 'password': password});
    _token = data['token'] as String?;
    _wsAuthFailed = false;
    _wsRetries = 0;
    return AuthSession.fromJson(Map<String, dynamic>.from(data['user'] ?? {}));
  }

  // Re-validate a previously stored token (used for auto-login) instead of
  // re-sending the password. GET /api/auth/me returns the raw user row.
  Future<AuthSession> resumeSession(String token) async {
    _token = token;
    _wsAuthFailed = false;
    _wsRetries = 0;
    final data = await _request('GET', '/auth/me');
    return AuthSession.fromJson(Map<String, dynamic>.from(data));
  }

  // JWTs are stateless — nothing to tell the server. This just clears the
  // local token so subsequent requests are unauthenticated.
  void logout() {
    _token = null;
    _wsAuthFailed = false;
    _wsRetries = 0;
    _stopPolling();
  }

  // ── Push notifications ──
  // Server-side push registration + per-user event preferences. See
  // backend/src/routes/notifications.js — everything below is scoped to the
  // authenticated caller.

  // POST /api/notifications/register — bind this phone's FCM token to the
  // signed-in user so the server can address pushes to it. Android only for
  // now; the server 400s any other platform.
  Future<void> registerPushToken(String token, {String platform = 'android', String? deviceLabel}) async {
    await _request('POST', '/notifications/register', body: {
      'token': token,
      'platform': platform,
      if (deviceLabel != null) 'deviceLabel': deviceLabel,
    });
  }

  // DELETE /api/notifications/register — drop this phone's token (on logout,
  // or when push is switched off). Scoped server-side to the caller, so
  // unregistering a token that isn't ours is a harmless no-op.
  Future<void> unregisterPushToken(String token) async {
    await _request('DELETE', '/notifications/register', body: {'token': token});
  }

  // GET /api/notifications/preferences — this user's per-event push toggles,
  // as { eventType: { pushEnabled: bool } }. Returns the inner map directly;
  // an empty map means the account has no rows yet (fresh user).
  Future<Map<String, dynamic>> getNotificationPrefs() async {
    final data = await _request('GET', '/notifications/preferences');
    final prefs = (data is Map) ? data['preferences'] : null;
    if (prefs is Map) return Map<String, dynamic>.from(prefs);
    return {};
  }

  // PUT /api/notifications/preferences — upsert event toggles. `prefs` has the
  // same shape getNotificationPrefs() returns. Returns 204, so nothing comes
  // back.
  Future<void> putNotificationPrefs(Map<String, dynamic> prefs) async {
    await _request('PUT', '/notifications/preferences', body: prefs);
  }

  // ── Data ──
  Future<List<Device>> getDevices() async {
    final data = await _request('GET', '/devices');
    return (data as List).map((e) => Device.fromJson(e)).toList();
  }

  // GET /api/positions — latest known position for every visible device.
  Future<List<Position>> getPositions() async {
    final data = await _request('GET', '/positions');
    return (data as List).map((e) => Position.fromJson(e)).toList();
  }

  // GET /api/positions/history — ordered breadcrumb trail for one device
  // over a time range. Replaces the old Traccar getRoute() call.
  Future<List<Position>> getPositionHistory({
    required int deviceId,
    required DateTime from,
    required DateTime to,
  }) async {
    final path = '/positions/history?deviceId=$deviceId'
        '&from=${Uri.encodeComponent(from.toUtc().toIso8601String())}'
        '&to=${Uri.encodeComponent(to.toUtc().toIso8601String())}';
    try {
      final data = await _request('GET', path);
      if (data == null) return [];
      return (data as List).map((e) => Position.fromJson(e)).toList();
    } catch (_) {
      return [];
    }
  }

  Future<List<Geofence>> getGeofences() async {
    final data = await _request('GET', '/geofences');
    return (data as List).map((e) => Geofence.fromJson(e)).toList();
  }

  // GET /api/events?from=&to=&type= — scoped server-side to devices the
  // caller can see, so there's no deviceId filter param to send (unlike
  // the old Traccar reports/events endpoint). `deviceIds` is accepted here
  // only so call sites don't need to change; it's applied as a client-side
  // filter so the parameter still means something if you pass a subset.
  Future<List<AppEvent>> getEvents({
    required DateTime from,
    required DateTime to,
    List<int>? deviceIds,
  }) async {
    final path = '/events?'
        'from=${Uri.encodeComponent(from.toUtc().toIso8601String())}'
        '&to=${Uri.encodeComponent(to.toUtc().toIso8601String())}';
    try {
      final data = await _request('GET', path);
      if (data == null) return [];
      final events = (data as List).map((e) => AppEvent.fromJson(e)).toList();
      if (deviceIds == null || deviceIds.isEmpty) return events;
      final idSet = deviceIds.toSet();
      return events.where((e) => idSet.contains(e.deviceId)).toList();
    } catch (_) {
      return [];
    }
  }

  // ── Immobilizer / GPRS commands ──
  // GET /api/devices/:id/commands — command history, newest first
  // (backend caps at 50). Used to show past attempts and to infer the
  // vehicle's current immobilized/not state from the latest command's
  // status, since no telemetry decoder reports live relay state yet
  // (see Position.blocked's doc comment in api_models.dart).
  Future<List<Command>> getCommands(int deviceId) async {
    final data = await _request('GET', '/devices/$deviceId/commands');
    if (data == null) return [];
    return (data as List).map((e) => Command.fromJson(e)).toList();
  }

  // POST /api/devices/:id/commands — queues an immobilizer command.
  // `type` must be 'engineStop' or 'engineResume'. Always returns 202
  // with the queued row; the command may still be in-flight (status
  // 'queued' or 'sent') by the time this resolves — poll getCommands()
  // or re-fetch to see it settle into 'acked'/'failed'. Throws
  // ApiAuthException (403) if the signed-in user isn't an admin.
  Future<Command> sendCommand(int deviceId, String type) async {
    final data = await _request('POST', '/devices/$deviceId/commands', body: {'type': type});
    return Command.fromJson(Map<String, dynamic>.from(data));
  }

  Future<List<Trip>> getTrips({
    required int deviceId,
    required DateTime from,
    required DateTime to,
  }) async {
    final path = '/reports/trips?deviceId=$deviceId'
        '&from=${Uri.encodeComponent(from.toUtc().toIso8601String())}'
        '&to=${Uri.encodeComponent(to.toUtc().toIso8601String())}';
    final data = await _request('GET', path);
    if (data == null) return [];
    return (data as List).map((e) => Trip.fromJson(e)).toList();
  }

  // GET /api/reports/ignition-trips — engine-on to engine-off sessions
  // (includes any idling within the session). More accurate than getTrips()
  // for "how long was this vehicle actually running", at the cost of not
  // splitting out idle periods as separate stops. Each trip includes an
  // `ignitionBased` flag — false means the device never reported ignition
  // and the backend fell back to movement-based segmentation instead.
  Future<List<Trip>> getIgnitionTrips({
    required int deviceId,
    required DateTime from,
    required DateTime to,
  }) async {
    final path = '/reports/ignition-trips?deviceId=$deviceId'
        '&from=${Uri.encodeComponent(from.toUtc().toIso8601String())}'
        '&to=${Uri.encodeComponent(to.toUtc().toIso8601String())}';
    try {
      final data = await _request('GET', path);
      if (data == null) return [];
      return (data as List).map((e) => Trip.fromJson(e)).toList();
    } catch (_) {
      return [];
    }
  }

  // GET /api/reports/summary — see services/reports.js getSummary(). One
  // row per device for the whole from/to range (backend accepts multiple
  // ?deviceId= params; this always passes exactly one and returns that
  // single row, or a zeroed one if the device had no positions in range —
  // the backend never omits a requested device from the response).
  Future<ReportSummary> getSummary({
    required int deviceId,
    required DateTime from,
    required DateTime to,
  }) async {
    final path = '/reports/summary?deviceId=$deviceId'
        '&from=${Uri.encodeComponent(from.toUtc().toIso8601String())}'
        '&to=${Uri.encodeComponent(to.toUtc().toIso8601String())}';
    final data = await _request('GET', path);
    final rows = (data as List? ?? []);
    if (rows.isEmpty) {
      return ReportSummary(deviceId: deviceId, distance: 0, averageSpeed: 0, maxSpeed: 0, engineHours: 0);
    }
    return ReportSummary.fromJson(Map<String, dynamic>.from(rows.first));
  }

  Future<List<TripStop>> getStops({
    required int deviceId,
    required DateTime from,
    required DateTime to,
  }) async {
    final path = '/reports/stops?deviceId=$deviceId'
        '&from=${Uri.encodeComponent(from.toUtc().toIso8601String())}'
        '&to=${Uri.encodeComponent(to.toUtc().toIso8601String())}';
    try {
      final data = await _request('GET', path);
      if (data == null) return [];
      return (data as List).map((e) => TripStop.fromJson(e)).toList();
    } catch (_) {
      return [];
    }
  }

  // ── WebSocket ──
  // Auth is via ?token=<jwt> on the connection URL — the backend can't read
  // custom headers on the WS handshake, see ws/server.js's own comment on
  // this. No subprotocol negotiation needed (that was a Traccar-specific
  // detail); a plain connection is enough here.
  void connectWebSocket() {
    if (_disposed || _token == null) return;
    _wsReconnectTimer?.cancel();

    // Guard against a second live socket. connectWebSocket() is reachable from
    // several places (login, auto-login, the reconnect timer, a manual
    // "reconnect"), and it used to happily overwrite _wsChannel/_wsSub,
    // orphaning the previous subscription and leaving both sockets open - the
    // app would then receive every position twice and burn battery on a
    // connection nobody was tracking.
    if (_wsSub != null) return;

    try {
      final wsUrl = '${serverUrl.replaceAll(RegExp(r'/$'), '').replaceFirst(RegExp(r'^https'), 'wss').replaceFirst(RegExp(r'^http'), 'ws')}/api/socket?token=${Uri.encodeComponent(_token!)}';

      final channel = WebSocketChannel.connect(Uri.parse(wsUrl));
      _wsChannel = channel;

      // NOTE: WebSocketChannel.connect() is lazy - it does not open the socket
      // and reports no failure. `ready` is the first signal that the handshake
      // actually completed. The old code called onWsConnectionChange(true)
      // immediately after connect(), so the UI showed a green "live" badge even
      // when the server was down or the token was rejected; it only turned red
      // after the first error callback arrived. Now the badge reflects reality.
      channel.ready.then((_) {
        if (_disposed) return;
        onWsConnectionChange?.call(true);
      }).catchError((Object e) {
        if (_disposed) return;
        debugPrint('[WS] handshake failed: $e');
        onWsConnectionChange?.call(false);
        _startPolling();
        _scheduleReconnect();
      });

      _wsSub = channel.stream.listen(
        (data) {
          if (_disposed) return;
          try {
            final msg = json.decode(data.toString());
            if (msg['devices'] != null) {
              final devices = (msg['devices'] as List).map((e) => Device.fromJson(e)).toList();
              onDevicesUpdate?.call(devices);
            }
            if (msg['positions'] != null) {
              final positions = (msg['positions'] as List).map((e) => Position.fromJson(e)).toList();
              onPositionsUpdate?.call(positions);
              onWsConnectionChange?.call(true);
            }
            if (msg['events'] != null) {
              final events = (msg['events'] as List).map((e) => AppEvent.fromJson(e)).toList();
              onEventsUpdate?.call(events);
            }
          } catch (_) {}
        },
        onError: (_) {
          if (_disposed) return;
          onWsConnectionChange?.call(false);
          _startPolling();
          _scheduleReconnect();
        },
        onDone: () {
          if (_disposed) return;
          onWsConnectionChange?.call(false);
          _startPolling();
          _scheduleReconnect();
        },
        cancelOnError: false,
      );
    } catch (_) {
      onWsConnectionChange?.call(false);
      _startPolling();
      _scheduleReconnect();
    }
  }

  void _startPolling() {
    _pollTimer?.cancel();
    // 30s here, deliberately slower than AppState's 10s catch-up timer. The
    // previous 30s/10s pair meant that whenever the socket was down the app
    // ran two independent full-device fetches on top of each other.
    _pollTimer = Timer.periodic(const Duration(seconds: 30), (_) async {
      if (_disposed) return;
      try {
        final devs = await getDevices();
        final pos  = await getPositions();
        // Push the result even when it is empty. `if (devs.isNotEmpty)` used to
        // mean that a user whose last vehicle was removed (or deleted while
        // offline) kept seeing the stale fleet forever - an empty list is
        // information too.
        onDevicesUpdate?.call(devs);
        onPositionsUpdate?.call(pos);
      } catch (_) {}
    });
  }

  void _stopPolling() {
    _pollTimer?.cancel();
    _pollTimer = null;
  }

  void _scheduleReconnect() {
    if (_disposed) return;

    // An invalid/expired token will never start working, so reconnecting every
    // few seconds forever just burns battery and hammers the server with a
    // request that is guaranteed to be refused. Give up and let the app fall
    // back to the REST timer; the next successful login restarts the socket.
    if (_wsAuthFailed) return;

    _wsRetries++;
    // Exponential backoff WITH jitter. The old code reset _wsRetries inside
    // connectWebSocket() and then immediately incremented it here, so the
    // "3s .. 60s" ramp never actually ramped: a server that was down was
    // retried every 3 seconds indefinitely.
    final backoffSeconds = (1 << (_wsRetries - 1).clamp(0, 5)).clamp(3, 60);
    final jitterMs = _random.nextInt(500 * _wsRetries.clamp(1, 4));
    final delay = Duration(milliseconds: backoffSeconds * 1000 + jitterMs);

    _wsReconnectTimer?.cancel();
    _wsReconnectTimer = Timer(delay, () {
      _stopPolling();
      // Drop the dead subscription so connectWebSocket()'s duplicate-connection
      // guard lets the new attempt through.
      _wsSub?.cancel();
      _wsSub = null;
      _wsChannel = null;
      connectWebSocket();
    });
  }

  void dispose() {
    _disposed = true;
    _wsReconnectTimer?.cancel();
    _pollTimer?.cancel();
    _wsSub?.cancel();
    _wsChannel?.sink.close();
    _client.close();
  }
}