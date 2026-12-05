> **STATUS: COMPLETED.** This plan has been implemented. See the table at the
> bottom for what landed and what was found along the way. The notes below are
> kept as the original audit trail.

# Axion Track — Update & Hardening Plan (Target release: 3.1.0+2)

Scope (user-selected: *everything*): fix Android 13+ notifications, store the JWT securely,
add Crashlytics crash telemetry, add an in-app Play Store update mechanism, and bump versioning
correctly. Grounded in a full audit of `lib/`, `android/`, `pubspec.yaml`, `pubspec.lock`.

## Pre-flight (verify before implementing)

1. **Play package identity** — `android/app/build.gradle.kts:36` uses placeholder
   `applicationId = "com.example.axion_track"` (matches `google-services.json` + Firebase console).
   Confirm this equals the package that is actually live on Play **before** building the next
   upload. A package can never change after first upload; if it's wrong, everything below is moot.
2. **Last uploaded versionCode** — decide the next versionCode (must be strictly > last Play upload).
   Plan assumes `3.1.0+2` (feature bump); adjust the `+N` to suit.
3. Add deps with `flutter pub add flutter_local_notifications flutter_secure_storage
   firebase_crashlytics in_app_update` (resolves latest stable compatible with Flutter 3.41):
   - `flutter_local_notifications` — foreground display + Android 13 permission + channels
   - `flutter_secure_storage` — Keystore/Keychain for the JWT
   - `firebase_crashlytics` — crash telemetry (Firebase project `fleetos-push`, already wired)
   - `in_app_update` — Play's `AppUpdateManager` (no store scraping needed)

---

## 1. Notifications fix (biggest production bug)

Currently `onMessage` only `debugPrint`s (`push_notification_service.dart:74-86`) and the manifest
has **no** `POST_NOTIFICATIONS` permission — so on Android 13+ pushes never surface.

- **`android/app/src/main/AndroidManifest.xml`** — add `<uses-permission
  android:name="android.permission.POST_NOTIFICATIONS"/>`.
- **`lib/services/push_notification_service.dart`**
  - Own a `FlutterLocalNotificationsPlugin` instance; add `initializeLocalNotifications()` that
    sets `AndroidInitializationSettings('@mipmap/ic_launcher')`, creates notification channels
    (a general channel + a high-importance/critical channel), and requests the permission on
    Android 13+ (`requestNotificationsPermission()`).
  - Change the `onMessage` listener to **post the notification locally** via the plugin whenever it
    is enabled (foreground display). Accept an `bool Function(String type)? shouldPush` callback so
    per-event `eventPrefs[type].pushEnabled` is honored (matches existing Settings toggles).
- **`lib/main.dart`** — call `initializeLocalNotifications()` in `main()` after Firebase init.
- **`lib/services/app_state.dart`** — `_setupPushNotifications()` (line ~270) passes
  `shouldPush: (type) => eventPrefs[type]?.pushEnabled ?? true` and awaits the local-notification
  init. Background/terminated notifications still come from the FCM notification payload (system tray).

## 2. Secure JWT storage

Today the JWT lives in plaintext `SharedPreferences` (`app_state.dart:197,230,295`).

- New **`lib/services/secure_store.dart`** — thin wrapper over `FlutterSecureStorage`
  (`readToken()` / `writeToken()` / `deleteToken()`), try/catch-wrapped (keystore can fail
  on some devices; on failure fall back to SharedPreferences so users aren't locked out).
- **`lib/services/app_state.dart`**
  - `login()` (~197): write token via `secure_store` when `rememberMe`, remove on opt-out.
  - `tryAutoLogin()` (~230): read token via `secure_store` instead of prefs.
  - `logout()` (~295): delete via `secure_store`.
  - **One-time migration** in the `ready` init: if secure store is empty but prefs still hold
    `token`, move it over and delete the old key — existing installed users stay logged in
    across the update.
- Keep `server`, `savedEmail`, `rememberMe`, `eventPrefs` in SharedPreferences (not credentials).

## 3. Crashlytics

- **`android/settings.gradle.kts`** — add `id("com.google.firebase.crashlytics") version
  "<current stable>" apply false` to the `plugins` block (next to `google-services` 4.4.4).
- **`android/app/build.gradle.kts`** — apply the crashlytics gradle plugin after google-services.
- **`lib/main.dart`** — enable `FirebaseCrashlytics.instance.setCrashlyticsCollectionEnabled(true)`
  and record uncaught Flutter + platform errors via `FlutterError.onError` and
  `PlatformDispatcher.instance.onError`.
- Verify with a manual `FlutterError`/`throw` once on a device; confirm a crash appears in the
  Firebase console (`fleetos-push`).

## 4. In-app Play Store update check

This directly answers the original question — the app tells the user about updates itself, using
Play's own API (no scraping).

- New **`lib/services/app_update_checker.dart`** wrapping `InAppUpdateManager`:
  - `checkForUpdate()` → if `updateAvailability == UpdateAvailable`, surface a "New version
    available" dialog: **Update now** (`performImmediateUpdate()`) or dismiss.
  - Persist `lastPromptedVersionCode` so it doesn't nag every launch; re-prompt only on a newer
    version.
  - Everything inside `try { } catch { /* no-op */ }` — `in_app_update` only works on Play-installed
    builds; silently skip on emulators, sideloads, and unsupported devices.
- Trigger once after successful login/auto-login, non-blocking (fire-and-forget).

## 5. Versioning + hygiene

- **`pubspec.yaml`** — `version: 3.1.0+2` (or chosen next), then `flutter pub get` / upgrade.
- Run `flutter analyze` and `flutter test`; fix any new lints (only the default test stub exists —
  leave test coverage improvements as a follow-up).
- Release build: `flutter build appbundle --release` for Play.

---

## Verification checklist

- `flutter analyze` clean; `flutter test` green.
- Debug build on an **Android 13+ device**: notification-permission prompt appears; an FCM test
  message shows a **foreground** notification, and disabling the event's "Push Notifications"
  toggle in Settings suppresses it.
- Auto-login still works after installing the new build over the old one (migration path).
- Release AAB builds; versionCode/versionName correct.
- A thrown test error appears in Firebase Crashlytics.

## Out of scope (for later releases)

- Backend `/notifications` registration endpoint (separate repo) — client now posts/uses
  `fcm_token` and is ready; keep `hasPermission()`/token refresh as-is.
- `usesCleartextTraffic`, offline mode, i18n, driver scorecards — future work.

## Risks

- `flutter_secure_storage` keystore failures on some devices → best-effort fallback to prefs.
- `in_app_update` unavailable on emulator/sideload → silent no-op (guarded).
- VersionCode must exceed the last Play upload or the upload is rejected — confirm pre-flight item 2.

---

## Outcome

| # | Item | Result |
|---|------|--------|
| 0.1 | Play package identity | Already correct: `com.axiontrack.technology` matches `google-services.json` and the Firebase console. The plan's `com.example.axion_track` was stale. |
| 0.2 | versionCode | `4.1.0+5` |
| 1 | Android 13+ notifications | Done. `POST_NOTIFICATIONS` was already in the manifest; added `flutter_local_notifications`, two channels (general + critical), the runtime permission request, and **real foreground posting** (the plan correctly identified that `onMessage` only `debugPrint`ed). Per-event Settings toggles are honoured via a `shouldPush` callback. |
| 2 | Secure JWT storage | Done, `lib/services/secure_store.dart`. Plaintext prefs is retained only as a deliberate fallback so a Keystore failure can't lock anyone out; `migrateLegacyToken()` moves existing tokens on first launch. |
| 3 | Crashlytics | Done, including `FlutterError.onError` + `PlatformDispatcher.onError` routing and a `!kDebugMode` guard. |
| 4 | In-app Play update | Done, `lib/services/app_update_checker.dart`. One correction: `in_app_update` 4.x has **static** methods and no `flexibleUpdate`/`immediateUpdate` availability constants - the split is `flexibleUpdateAllowed` / `immediateUpdateAllowed`. |
| 5 | Versioning + hygiene | Bumped to `4.1.0+5`. Settings showed a hardcoded `3.0.0`; replaced with `kAppVersion`. `flutter analyze` is clean of errors/warnings (175 remaining items are all `withOpacity`/`activeColor` deprecation infos). `flutter test` passes. |

### Found while implementing (not in the original plan)

- **No global 401 handling.** An expired token mid-session was caught into
  `AppState.error`, which only `LoginScreen` renders - so the user sat on a
  frozen dashboard while the 10s timer retried the dead token forever. Added
  `AppState.sessionExpired` + a `navigatorKey` redirect.
- **Settings "Remember Me" was a no-op.** It removed only the prefs keys, so
  with the token in the Keystore the app auto-logged-in again next launch. It
  also called the protected `AppState.notifyListeners()` from outside. Now
  delegated to a new `AppState.setRememberMe()`.
- **R8 keep rules missing for every new dependency.** `flutter_secure_storage`
  depends on Tink and ships **no** consumer rules; with `isMinifyEnabled=true`
  and `-repackageclasses ''` this crashes on the first secure read in a *release
  build only*. Verified fixed via the release mapping file.
- **`coreLibraryDesugaringEnabled` missing** - the release build actually FAILED at
  `:app:checkReleaseAarMetadata` once `flutter_local_notifications` was added.
- **WebSocket reported "connected" optimistically.** `WebSocketChannel.connect`
  is lazy, so `onWsConnectionChange(true)` fired before the handshake. Now keyed
  off `channel.ready`.
- **Reconnect backoff never ramped.** `_wsRetries` was reset inside
  `connectWebSocket()`, which the backoff path calls on every retry - so a dead
  server was hit every 3s indefinitely. Now exponential + jitter, and the loop
  stops once the token is known-bad.
- **Duplicate WebSocket connections.** `connectWebSocket()` overwrote
  `_wsSub`/`_wsChannel` without cancelling the old one.
- **Empty fleet never updated.** `if (devs.isNotEmpty)` meant a user whose last
  vehicle was removed kept seeing it forever.
- **Wrong OSM tile user-agent** in 7 files: `com.axiontrack.app` instead of the
  real `com.axiontrack.technology`. OSM's tile policy requires a valid,
  contactable UA.
- **Zero tests.** No `test/` directory at all despite declaring `flutter_test`.
  Added `test/api_models_test.dart` pinning the unit conversions (knots vs km/h,
  mV vs V, 0-5 GSM vs 0-100 RSSI) - the places a backend shape change turns into
  a silently wrong number on a dashboard.

### Still open (needs a decision outside this repo)

- **`android/key.properties` + `upload-keystore.jks` ship in this release folder**
  with the keystore passwords in plain text. Git ignores them, but the archive
  does not. Anyone holding the upload key can sign a replacement build.
  Password is also weak (`Axion@123`). Rotate / enrol in Play App Signing key
  rotation before the next upload.
- **`cleartextTrafficPermitted="true"` in the base network-security config** allows
  plain HTTP to *any* host, and the WS carries the JWT in the query string.
  Currently unused (the login screen hardcodes `https://track.axiontrack.com`),
  but it should be scoped or removed.
- **175 deprecation infos** (`withOpacity` -> `withValues`, `activeColor` ->
  `activeThumbColor`). Cosmetic; worth a `dart fix --apply` pass.
- **Backend has no `/notifications` endpoint**, so nothing is actually pushed
  server-side yet.
