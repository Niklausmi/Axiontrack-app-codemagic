// lib/models/api_models.dart
//
// Wire models for the Axion Track backend (Node/Express — see
// backend/src/routes/*.js). The backend's JSON shapes were deliberately
// kept close to Traccar's for an easy migration (camelCase deviceId,
// attributes.ignition, etc.) so most of these still look familiar — the
// real differences are: JWT bearer auth instead of session cookies/Basic
// auth, server-side push-token registration, and slimmer trip/stop
// records (no address/geocoding).
//
// /commands (see Command below) is real: GET/POST /devices/:id/commands
// backs the immobilizer feature in vehicle_detail_screen.dart's Commands
// tab. POST is admin-only server-side (requireAdmin in routes/devices.js)
// and always returns 202 — the command is queued, not necessarily sent
// yet (see backend/src/services/commandQueue.js for why).

class AuthSession {
  final int id;
  final String name;
  final String email;
  final String role; // 'user' | 'admin' | 'platform_admin'
  final int? orgId;

  AuthSession({
    required this.id,
    required this.name,
    required this.email,
    required this.role,
    this.orgId,
  });

  bool get administrator => role == 'admin' || role == 'platform_admin';

  // Login response is { token, user: {...} } — see auth.js.
  factory AuthSession.fromJson(Map<String, dynamic> j) => AuthSession(
        id: j['id'] ?? 0,
        name: j['name'] ?? '',
        email: j['email'] ?? '',
        role: j['role'] ?? 'user',
        orgId: j['orgId'],
      );
}

class Device {
  final int id;
  final String name;
  final String uniqueId;
  final String status;
  final DateTime? lastUpdate;
  final int? groupId;
  final String? phone;
  final String? model;
  final String? contact;
  final String? category;
  final Map<String, dynamic> attributes;

  Device({
    required this.id,
    required this.name,
    required this.uniqueId,
    required this.status,
    this.lastUpdate,
    this.groupId,
    this.phone,
    this.model,
    this.contact,
    this.category,
    required this.attributes,
  });

  factory Device.fromJson(Map<String, dynamic> j) => Device(
        id: j['id'] ?? 0,
        name: j['name'] ?? 'Unknown',
        uniqueId: j['uniqueId'] ?? '',
        status: j['status'] ?? 'offline',
        lastUpdate: j['lastUpdate'] != null ? DateTime.tryParse(j['lastUpdate']) : null,
        groupId: j['groupId'],
        phone: j['phone'],
        model: j['model'],
        contact: j['contact'],
        category: j['category'],
        attributes: Map<String, dynamic>.from(j['attributes'] ?? {}),
      );

  Device copyWith({String? status}) => Device(
        id: id, name: name, uniqueId: uniqueId,
        status: status ?? this.status,
        lastUpdate: lastUpdate, groupId: groupId,
        phone: phone, model: model, contact: contact,
        category: category, attributes: attributes,
      );
}

class Position {
  final int id;
  final int deviceId;
  final DateTime? fixTime;   // sourced from the backend's `deviceTime`
  final DateTime? serverTime;
  final double latitude;
  final double longitude;
  final double altitude;
  final double speed; // knots — the backend stores/reports speed in knots, same as before
  final double course;
  final String? address; // backend doesn't reverse-geocode; always null for now
  final bool valid;
  final int? satellitesCount; // top-level `satellites` wire field — see below
  final Map<String, dynamic> attributes;

  Position({
    required this.id,
    required this.deviceId,
    this.fixTime,
    this.serverTime,
    required this.latitude,
    required this.longitude,
    required this.altitude,
    required this.speed,
    required this.course,
    this.address,
    required this.valid,
    this.satellitesCount,
    required this.attributes,
  });

  // Backend sends speed in knots — multiply by 1.852 to get km/h
  // (NOT * 3.6 — that's the m/s → km/h factor, which is wrong here)
  double get speedKmh => speed * 1.852;

  bool? get ignition => attributes['ignition'] as bool?;
  // No fuel-level IO is decoded for Teltonika/GT06 devices today (see
  // IO_MAP in backend/src/protocols/teltonika.js) — always null until a
  // fuel sensor integration exists. Kept as a getter so the UI doesn't
  // need to change the moment one is added.
  double? get fuel => (attributes['fuel'] as num?)?.toDouble();
  // Internal backup-battery *level* (0-100%, AVL ID 113 → batteryLevel).
  double? get batteryLevel => (attributes['batteryLevel'] as num?)?.toDouble();
  // Internal backup-battery *voltage* (AVL ID 67 → batteryVoltage, sent in
  // millivolts — divide by 1000 for volts).
  double? get batteryVoltage {
    final mv = (attributes['batteryVoltage'] as num?)?.toDouble();
    return mv != null ? mv / 1000 : null;
  }
  // External/alternator voltage (AVL ID 66 → externalVoltage, millivolts).
  // This is what "power"/"V" readouts in the UI actually mean — Traccar's
  // `attributes.power` key doesn't exist on this backend at all.
  double? get power {
    final mv = (attributes['externalVoltage'] as num?)?.toDouble();
    if (mv != null) return mv / 1000;
    return (attributes['power'] as num?)?.toDouble();
  }
  // The backend sends satellite count as a top-level `satellites` field on
  // the position object (from the devices/positions/GPS fix data directly),
  // not nested under attributes the way Traccar's `attributes.sat` was —
  // falling back to the old attribute keys too in case that ever changes.
  int? get satellites => satellitesCount ?? attributes['satellites'] as int? ?? attributes['sat'] as int?;
  // No charging-relay signal is decoded today — always null until a
  // decoder maps an IO id to it.
  bool? get charging => attributes['charge'] as bool?;
  // No decoder maps an IO to a live blocked/immobilizer-relay-state
  // signal yet, so this is normally null — the Commands tab instead
  // infers immobilized/not from the latest command's status (see
  // Command below and _CommandsTab in vehicle_detail_screen.dart).
  bool? get blocked => attributes['blocked'] as bool?;
  // `totalDistance` (AVL ID 16) is the real cumulative-distance reading;
  // "odometer" is just an alias for the same concept in the UI.
  double? get odometer => (attributes['odometer'] as num?)?.toDouble() ?? totalDistance;
  double? get totalDistance => (attributes['totalDistance'] as num?)?.toDouble();
  // GSM signal, 0-5 bars (AVL ID 21 → gsmSignal) — NOT the same scale as
  // Traccar's `attributes.rssi` (0-100). `rssi` below converts to keep the
  // existing 0-100 UI code (percentage chips, signal-bar widgets) working
  // unchanged.
  int? get gsmSignal => (attributes['gsmSignal'] as num?)?.toInt();
  int? get rssi {
    final raw = (attributes['rssi'] as num?)?.toInt();
    if (raw != null) return raw;
    final gsm = gsmSignal;
    return gsm != null ? (gsm.clamp(0, 5) * 20) : null;
  }
  // No engine-hours position attribute exists — engine hours is only
  // computed as an aggregate report field (services/reports.js
  // `engineHours`), not tracked per-position. Always null here.
  double? get hours => (attributes['hours'] as num?)?.toDouble();
  String? get result => attributes['result'] as String?;
  // Raw digital input 1 state — the backend's IO_MAP names this `din1`
  // (boolean), not `di1`/`in1`/`input1` like the old Traccar attribute
  // aliases assumed.
  bool? get digitalInput1 => attributes['din1'] as bool?;

  factory Position.fromJson(Map<String, dynamic> j) => Position(
        id: j['id'] ?? 0,
        deviceId: j['deviceId'] ?? 0,
        // Backend's wire key is `deviceTime` (see toWirePosition() across
        // routes/positions.js, routes/devices.js, ws/server.js) — falling
        // back to `fixTime` too in case an older/alternate endpoint ever
        // sends that key instead.
        fixTime: (j['deviceTime'] ?? j['fixTime']) != null
            ? DateTime.tryParse(j['deviceTime'] ?? j['fixTime'])
            : null,
        serverTime: j['serverTime'] != null ? DateTime.tryParse(j['serverTime']) : null,
        latitude: (j['latitude'] as num?)?.toDouble() ?? 0,
        longitude: (j['longitude'] as num?)?.toDouble() ?? 0,
        altitude: (j['altitude'] as num?)?.toDouble() ?? 0,
        speed: (j['speed'] as num?)?.toDouble() ?? 0,
        course: (j['course'] as num?)?.toDouble() ?? 0,
        address: j['address'],
        valid: j['valid'] ?? false,
        satellitesCount: (j['satellites'] as num?)?.toInt(),
        attributes: Map<String, dynamic>.from(j['attributes'] ?? {}),
      );
}

class AppEvent {
  final int id;
  final int deviceId;
  final String type;
  final DateTime? eventTime;
  final DateTime? serverTime;
  final int? geofenceId;
  final int? positionId;
  final Map<String, dynamic> attributes;

  // Position snapshot at the time of the event — top-level fields on the
  // wire object (joined from the positions table server-side, see
  // events.js's toWire()), NOT nested under `attributes`. Only populated
  // by GET /api/events (REST); events pushed live over the WebSocket
  // don't currently include these (see ws/server.js's toWireEvent — it
  // sends a slimmer shape), so a live-pushed event may show null here
  // until the next REST refresh fills it in.
  final double? latitude;
  final double? longitude;
  final double? speedKnots;

  bool read;

  AppEvent({
    required this.id,
    required this.deviceId,
    required this.type,
    this.eventTime,
    this.serverTime,
    this.geofenceId,
    this.positionId,
    required this.attributes,
    this.latitude,
    this.longitude,
    this.speedKnots,
    this.read = false,
  });

  String get severity => (attributes['severity'] as String?) ?? 'info';
  double? get speedKmh => speedKnots != null ? speedKnots! * 1.852 : null;
  bool get hasLocation => latitude != null && longitude != null;

  factory AppEvent.fromJson(Map<String, dynamic> j) => AppEvent(
        id: j['id'] ?? 0,
        deviceId: j['deviceId'] ?? 0,
        type: j['type'] ?? 'unknown',
        // events.js's toWire() doesn't send a separate `eventTime` — every
        // event is timestamped by `serverTime` — kept as a fallback source
        // in case a future endpoint adds a distinct device-side event time.
        eventTime: j['eventTime'] != null ? DateTime.tryParse(j['eventTime']) : null,
        serverTime: j['serverTime'] != null ? DateTime.tryParse(j['serverTime']) : null,
        geofenceId: j['geofenceId'],
        positionId: j['positionId'],
        attributes: Map<String, dynamic>.from(j['attributes'] ?? {}),
        latitude: (j['latitude'] as num?)?.toDouble(),
        longitude: (j['longitude'] as num?)?.toDouble(),
        speedKnots: (j['speed'] as num?)?.toDouble(),
        read: j['read'] as bool? ?? false,
      );
}

// Wire model for backend/src/routes/devices.js's toWireCommand(). Backs
// the immobilizer feature: 'engineStop' cuts the relay, 'engineResume'
// restores it (see backend/src/services/deviceCommands.js for the
// GT06 "RELAY,1#/0#" vs Teltonika "setdigout 1/0" mapping per device
// protocol — the mobile client never needs to know which).
class Command {
  final int id;
  final int deviceId;
  final String type; // 'engineStop' | 'engineResume'
  final String commandText;
  final String status; // 'queued' | 'sent' | 'acked' | 'failed'
  final String? error;
  final DateTime? createdAt;
  final DateTime? sentAt;
  final DateTime? ackedAt;
  final String? response;

  Command({
    required this.id,
    required this.deviceId,
    required this.type,
    required this.commandText,
    required this.status,
    this.error,
    this.createdAt,
    this.sentAt,
    this.ackedAt,
    this.response,
  });

  bool get isEngineStop => type == 'engineStop';

  factory Command.fromJson(Map<String, dynamic> j) => Command(
        id: j['id'] ?? 0,
        deviceId: j['deviceId'] ?? 0,
        type: j['type'] ?? '',
        commandText: j['commandText'] ?? '',
        status: j['status'] ?? 'queued',
        error: j['error'],
        createdAt: j['createdAt'] != null ? DateTime.tryParse(j['createdAt']) : null,
        sentAt: j['sentAt'] != null ? DateTime.tryParse(j['sentAt']) : null,
        ackedAt: j['ackedAt'] != null ? DateTime.tryParse(j['ackedAt']) : null,
        response: j['response'],
      );
}

class Trip {
  final int deviceId;
  final DateTime? startTime;
  final DateTime? endTime;
  final double distance; // meters
  final double maxSpeed;     // knots
  final double averageSpeed; // knots
  final int duration; // ms
  final int idleTime; // ms — time within this trip spent stopped/idling
  final String? driverName;

  Trip({
    required this.deviceId,
    this.startTime,
    this.endTime,
    required this.distance,
    required this.maxSpeed,
    required this.averageSpeed,
    required this.duration,
    this.idleTime = 0,
    this.driverName,
  });

  double get distanceKm => distance / 1000;
  double get maxSpeedKmh     => maxSpeed     * 1.852;
  double get averageSpeedKmh => averageSpeed * 1.852;
  String get durationStr {
    final s = duration ~/ 1000;
    final h = s ~/ 3600;
    final m = (s % 3600) ~/ 60;
    final sec = s % 60;
    if (h > 0) return '${h}h ${m}min ${sec}s';
    if (m > 0) return '${m}min ${sec}s';
    return '${sec}s';
  }

  // GET /api/reports/trips — see services/reports.js getTrips(). No
  // start/end address or coordinates: the backend doesn't reverse-geocode
  // or return trip endpoints, only aggregate stats. If a trip start/end
  // pin is ever needed, pull it from ApiService.getPositionHistory()
  // for the same device/time range instead.
  factory Trip.fromJson(Map<String, dynamic> j) => Trip(
        deviceId: j['deviceId'] ?? 0,
        startTime: j['startTime'] != null ? DateTime.tryParse(j['startTime']) : null,
        endTime: j['endTime'] != null ? DateTime.tryParse(j['endTime']) : null,
        distance: (j['distance'] as num?)?.toDouble() ?? 0,
        maxSpeed: (j['maxSpeed'] as num?)?.toDouble() ?? 0,
        averageSpeed: (j['averageSpeed'] as num?)?.toDouble() ?? 0,
        duration: (j['duration'] as num?)?.toInt() ?? 0,
        idleTime: (j['idleTime'] as num?)?.toInt() ?? 0,
        driverName: j['driverName'],
      );
}

class TripStop {
  final int deviceId;
  final DateTime? startTime;
  final DateTime? endTime;
  final int duration;
  final int engineHours; // ms — see services/reports.js runEngineHoursMs()
  final double spentFuel; // always 0 for now — no fuel-consumption-rate data to derive it from
  final double? latitude;
  final double? longitude;
  final String? address; // backend doesn't reverse-geocode; always null for now

  TripStop({
    required this.deviceId,
    this.startTime,
    this.endTime,
    required this.duration,
    this.engineHours = 0,
    this.spentFuel = 0,
    this.latitude,
    this.longitude,
    this.address,
  });

  String get durationStr {
    final s = duration ~/ 1000;
    final h = s ~/ 3600;
    final m = (s % 3600) ~/ 60;
    final sec = s % 60;
    if (h > 0) return '${h}h ${m}min ${sec}s';
    if (m > 0) return '${m}min ${sec}s';
    return '${sec}s';
  }

  factory TripStop.fromJson(Map<String, dynamic> j) => TripStop(
        deviceId: j['deviceId'] ?? 0,
        startTime: j['startTime'] != null ? DateTime.tryParse(j['startTime']) : null,
        endTime: j['endTime'] != null ? DateTime.tryParse(j['endTime']) : null,
        duration: (j['duration'] as num?)?.toInt() ?? 0,
        engineHours: (j['engineHours'] as num?)?.toInt() ?? 0,
        spentFuel: (j['spentFuel'] as num?)?.toDouble() ?? 0,
        latitude: (j['latitude'] as num?)?.toDouble(),
        longitude: (j['longitude'] as num?)?.toDouble(),
        address: j['address'],
      );
}

// GET /api/reports/summary — see services/reports.js getSummary(). One
// aggregate row per requested device covering the whole from/to range
// (distance, engine hours, speed stats) — this is the "Daily Summary" /
// "Fleet Summary" report tiles' data source. spentFuel is always 0 (see
// TripStop's doc comment — same reason: no consumption-rate data).
class ReportSummary {
  final int deviceId;
  final double distance;      // meters
  final double averageSpeed;  // knots
  final double maxSpeed;      // knots
  final int engineHours;      // ms
  final double spentFuel;

  ReportSummary({
    required this.deviceId,
    required this.distance,
    required this.averageSpeed,
    required this.maxSpeed,
    required this.engineHours,
    this.spentFuel = 0,
  });

  double get distanceKm => distance / 1000;
  double get averageSpeedKmh => averageSpeed * 1.852;
  double get maxSpeedKmh => maxSpeed * 1.852;

  factory ReportSummary.fromJson(Map<String, dynamic> j) => ReportSummary(
        deviceId: j['deviceId'] ?? 0,
        distance: (j['distance'] as num?)?.toDouble() ?? 0,
        averageSpeed: (j['averageSpeed'] as num?)?.toDouble() ?? 0,
        maxSpeed: (j['maxSpeed'] as num?)?.toDouble() ?? 0,
        engineHours: (j['engineHours'] as num?)?.toInt() ?? 0,
        spentFuel: (j['spentFuel'] as num?)?.toDouble() ?? 0,
      );
}

class Geofence {
  final int id;
  final String name;
  final String area;
  final String? description;

  Geofence({required this.id, required this.name, required this.area, this.description});

  factory Geofence.fromJson(Map<String, dynamic> j) => Geofence(
        id: j['id'] ?? 0,
        name: j['name'] ?? '',
        area: j['area'] ?? '',
        description: j['description'],
      );
}

// Device computed status
enum DeviceStatus { running, stopped, idle, offline, nodata, expired }

DeviceStatus computeStatus(Device device, Position? pos) {
  // Check if we have a recent position (within 10 minutes). The backend's
  // device.status only ever flips to 'offline' via the periodic offline
  // sweep (see services/offlineSweep.js) — it can lag a few minutes behind
  // real position data, so if a position came in recently, trust that over
  // the stored status.
  final posTimestamp = pos?.serverTime ?? pos?.fixTime;
  final hasRecentPos = posTimestamp != null &&
      DateTime.now().difference(posTimestamp.toLocal()).inMinutes < 10;

  // Offline: no recent position AND the backend confirms offline.
  // (The backend only ever reports 'online' or 'offline' — no 'unknown'
  // status exists in this schema, unlike Traccar.)
  if (device.status == 'offline' && !hasRecentPos) return DeviceStatus.offline;

  // Device is online (or has a recent position — override stale offline status)
  if (pos == null) return DeviceStatus.stopped;

  if (pos.speedKmh > 2)        return DeviceStatus.running;
  if (pos.ignition == true)    return DeviceStatus.idle;    // engine on, not moving
  if (pos.ignition == false)   return DeviceStatus.stopped; // engine off
  return DeviceStatus.stopped; // no ignition data — default to stopped
}

String statusLabel(DeviceStatus s) {
  switch (s) {
    case DeviceStatus.running: return 'Running';
    case DeviceStatus.stopped: return 'Stopped';
    case DeviceStatus.idle:    return 'Idle';
    case DeviceStatus.offline: return 'Offline';
    case DeviceStatus.nodata:  return 'No Data';
    case DeviceStatus.expired: return 'Expired';
  }
}

class EventPref {
  bool showInApp;
  bool pushEnabled;

  EventPref({this.showInApp = true, this.pushEnabled = true});

  Map<String, dynamic> toJson() => {'showInApp': showInApp, 'pushEnabled': pushEnabled};
  factory EventPref.fromJson(Map<String, dynamic> json) => EventPref(
    showInApp: json['showInApp'] ?? true,
    pushEnabled: json['pushEnabled'] ?? true,
  );
}