# Axion Track — GPS Fleet Management Mobile App

**Axion Track** is a real-time GPS fleet-tracking client for Android (and iOS).
It shows your tracked vehicles on a live map, streams positions over a
WebSocket, raises in-app alerts, immobilizes engines remotely, and exports
reports — all sitting on top of a Traccar-style Node/Express backend.

> Package: `axion_track` · Version `4.1.0+5` · Flutter `>=3.3.0`

---

## Table of contents

- [What it does](#what-it-does)
- [Architecture](#architecture)
- [Project layout](#project-layout)
- [Getting started](#getting-started)
- [Authentication & auto-login](#authentication--auto-login)
- [Push notifications](#push-notifications)
- [Sensors & immobilizer keys](#sensors--immobilizer-keys)
- [Reports](#reports)
- [Building](#building)
- [Troubleshooting](#troubleshooting)

---

## What it does

- **Live tracking** — every vehicle streams position/speed/ignition in
  real time over a WebSocket; a REST fallback keeps data flowing if the
  socket drops.
- **Interactive map** — OpenStreetMap tiles (Streets / Satellite / Dark),
  street-level and live route trails, follow-vehicle.
- **Alerts & events** — geofence entry/exit, overspeed, hard braking, power
  cut, GPS jamming, tilt/alarm. Unread alerts are tracked with a badge.
- **Immobilizer / commands** — an admin can immobilize (or release) a
  vehicle's engine remotely; command history is retained.
- **Reports** — trip / stops / speed / alerts / distance summaries with a
  real viewer (dashboard, tabular, and chart views).
- **Sensors** — battery, external power, GPS, GSM signal, RPM, temperature,
  fuel, and any raw attribute the tracker reports as "extra" sensors.
- **Security** — JWT session, "remember me", **biometric unlock** (Face ID /
  fingerprint), and a scoped command authorization check.
- **Theme** — premium glassmorphism design system with light / dark / system
  modes.

---

## Architecture

```
                    ┌─────────────────────────────────┐
                    │   Node/Express backend          │
                    │  (Traccar-family REST + WS)     │
                    └───────────────┬─────────────────┘
                         REST           │ WebSocket
                     /api/devices…     /api/socket?token=
                          │         (live device/position/event push)
                          ▼         ▼
                 ┌──────────────────────────┐
                 │  ApiService (api_service)│────┐  push model→UI
                 │  WebSocket + REST client │    │
                 └──────────┬───────────────┘    │
                            ▼                    ▼
                 ┌────────────────────┐   ┌───────────────┐
                 │ AppState (Provider│   │ Keystore/Keychain + SharedPreferences
                 │ ChangeNotifier)   │   │ local_auth     │
                 └─────────┬─────────┘   │ Firebase FCM   │
                           │             └───────────────┘
                           ▼
                 ┌──────────────────────────┐
                 │  Screens (Home, Map,     │
                 │  Vehicle Detail, Reports,│
                 │  Sensors, Live Tracking, │
                 │  Status, Settings)       │
                 └──────────────────────────┘
```

### Refresh model (single source of truth)

`AppState` owns **one** 10-second auto-refresh timer (started on login /
auto-login, cancelled on logout). Every screen used to run its own
`Timer.periodic` calling the same full refresh — those per-screen timers
overlapped and fired duplicate REST requests. Today the WebSocket streams
live data, the single `AppState` timer is the catch-up/fallback, and
`refresh()` is guarded against re-entrancy so refreshes never overlap.

---

## Project layout

```
lib/
├── main.dart                     # App entry: theme + providers + auto-login
├── models/
│   └── api_models.dart           # Device / Position / Event / Geofence models
├── services/
│   ├── api_service.dart          # REST client + WebSocket + polling fallback
│   ├── app_state.dart            # AppState ChangeNotifier (the store)
│   ├── push_notification_service.dart   # FCM push (token/foreground/bg)
│   └── secure_store.dart           # JWT in Keystore/Keychain (+ prefs fallback)
│   └── app_update_checker.dart     # Play in-app update check
├── screens/
│   ├── login_screen.dart
│   ├── home_screen.dart          # Dashboard / Vehicles / Map / Alerts / Settings
│   ├── status_screen.dart        # per-vehicle action sheet
│   ├── map_screen.dart           # live interactive map
│   ├── vehicle_detail_screen.dart# Dashboard/Trips/Alerts/Reports/Sensor/Commands
│   ├── report_viewer_screen.dart  # the real report viewer
│   ├── sensors_screen.dart       # telemetry sensor grid
│   ├── live_tracking_screen.dart # 10s live route trail
│   ├── secondary_screens.dart, history_screen.dart, etc.
├── utils/
│   ├── theme.dart                # AppColors / AppText / AppRadius / AppMotion
│   ├── version.dart               # kAppVersion / kAppBuildNumber
│   └── external_maps.dart        # open-in-Google-Maps helpers
    └── widgets/
    ├── shared_widgets.dart       # glass cards, status pills, empty state
    └── glass_widgets.dart        # glassmorphism design-system widgets
```

---

## Getting started

```bash
flutter pub get
flutter run            # pick your device/emulator
flutter run -d <deviceId>
```

You need a reachable Axion Track backend. The server URL is entered on the
login screen and remembered for next launch when **Remember me** is on.

---

## Authentication & auto-login

- Login posts `POST /api/auth/login` and stores a JWT **token** (never the
  password). The token is held in the **Android Keystore / iOS Keychain** via
  `services/secure_store.dart`, not in plaintext `SharedPreferences`. Reads and
  writes are best-effort: if the keystore is unavailable the store falls back to
  the legacy prefs key so a signed-in user is never locked out, and
  `SecureStore.migrateLegacyToken()` copies pre-existing tokens across on the
  first launch after the update.
- A token the server rejects **mid-session** (401 after login) sets
  `AppState.sessionExpired`; the app shell routes back to `/login` and deletes
  the dead token. Previously the 401 landed in `AppState.error`, which only the
  login screen renders — so an expired token left the user on a frozen dashboard
  while the refresh timer retried it every 10s.
- On app start, `AppState.tryAutoLogin()` re-validates the stored token via
  `GET /api/auth/me`. If the token is valid it connects the WebSocket and
  restores the session automatically — a token that was only temporarily
  rejected (no network at cold start) is **kept**, so you don't get logged
  out by a flaky first-connection.
- **Remember me** persists `rememberMe` + the saved email. Turning it off
  clears the token, requiring a fresh login each launch.
- **Biometric unlock** — if the device has Face ID / fingerprint enrolled,
  the app can unlock to the stored session after a successful scan
  (`local_auth`). Your biometric setting is only applied after a
  successful verification.

No password reset / change endpoint exists on this backend. Both the
login **Forgot password?** link and the Settings **Change Password** action
explain that resets are handled by your fleet administrator (they no longer
silently do nothing).

---

## Push notifications

Firebase Cloud Messaging is wired up client-side:

- `FirebaseMessaging` token is fetched and persisted (`fcm_token`).
- **`POST_NOTIFICATIONS`** is declared in the manifest and requested at runtime
  on Android 13+ via `AndroidFlutterLocalNotificationsPlugin
  .requestNotificationsPermission()`.
- Two channels are created at startup: `axion_general` (default importance) and
  `axion_critical` (max importance, alarm category). Power cut, tampering,
  jamming, SOS, GPS-antenna-cut and accident go to the critical channel so they
  are heads-up rather than silently landing in the tray.
- **Foreground messages are posted as real notifications** through
  `flutter_local_notifications`. This used to be a bare `debugPrint`, which meant
  a data-only push arriving while the app was open produced *no* notification at
  all — the OS only draws the tray notification for background/terminated
  pushes. The per-event "Push Notifications" toggles in Settings are honoured via
  the `shouldPush` callback passed to `PushNotificationService.initialize()`.
- Background/terminated messages are handled by a top-level
  `@pragma('vm:entry-point')` handler on Android.
- iOS shows alerts when the app is in the foreground.

> Note: the backend currently has no `/notifications` push pipeline — the
> token is stored locally and refreshed, ready for when a registration
> endpoint exists. The notification plumbing is nonetheless complete and tested,
> so turning push on server-side needs no further client work; the live
> refresh + WebSocket carry the realtime load today.

---

## Sensors & immobilizer keys

Trackers don't always use Traccar's canonical attribute names. The Sensors
screen and the immobilizer therefore match several common aliases per
sensor, so values render even when a tracker reports e.g. `batteryVoltage`
instead of `battery`, `engineRpm` instead of `rpm`, or `gsmSignal` instead
of `rssi`. Raw attributes that match no known sensor are shown as "extra"
rows rather than dropped.

---

## Reports

The **Reports** tab opens a real viewer (`ReportViewerScreen`) with
master / trips / stops / speed / alerts summaries — replacing the old
placeholder that rendered only a "report for…" stub. Report rows deep-link
to the full viewer for the selected device and date range.

---

## Building

> **Signing.** `android/key.properties` and `android/app/upload-keystore.jks`
> are git-ignored, but this release folder ships with both of them present in
> plain text (`key.properties` holds the keystore passwords). Keep the keystore
> and `key.properties` out of any archive you hand to a third party — whoever
> holds the upload key can sign a build that replaces this app on Play. If this
> copy has already been shared, treat the key as compromised and enrol in Play
> App Signing key rotation before the next upload.

Production APK:

```bash
flutter build apk --release --split-per-abi
# or
flutter build appbundle --release
```

Launcher icon regeneration (after editing `assets/`):

```bash
dart run flutter_launcher_icons
```

---

## Troubleshooting

- **Data isn't updating?** Confirm the WebSocket is connected (`WS` badge on
  the Alerts screen). The badge reflects the *actual* handshake result via
  `WebSocketChannel.ready`, not merely "we called connect()". When the socket
  drops the app falls back to 30s REST polling and reconnects with exponential
  backoff plus jitter (3s → 60s) — you shouldn't need to do anything.
- **You were signed out unexpectedly?** That is the intended behaviour for a
  token the server rejected (HTTP 401). The app routes back to the login screen
  and deletes the dead token rather than sitting on a stale dashboard.
  If instead the app stays signed in but shows an error on a *single* screen,
  that is usually one failing endpoint, not an expired session.
- **"Command rejected: …"** — the immobilizer/engineStopped command was
  refused by the server (e.g. non-admin or unsupported for the device
  protocol). Command history retains the failure so you can see why.
- **Battery shows "—" on the Sensors screen** even though the tracker is
  on: the tracker firmware may use a different attribute key. Check the
  raw sensor dump at the bottom of the Sensors screen — if the value is
  there under an unhandled name, it can be added as an alias.
- **Dark theme date pickers** are themed by the app; the OS pickers use the
  active system brightness.

---

*Axion Track — realtime fleet telemetry in your pocket.*
#   A x i o n t r a c k _ w e b  
 #   A x i o n t r a c k _ a p p  
 #   A x i o n t r a c k _ a p p  
 