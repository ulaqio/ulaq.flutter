# Changelog

## 1.3.1

- Upgraded `io.ulaq:ulaq-android` to `1.3.1` (eliminates Android background BroadcastReceiver ANRs via hard 4.5s `goAsync()` watchdog lease, isolated daemon executors, zero main-thread `SharedPreferences`/Binder IPC in `UlaqMessagingReceiver` and `UlaqInitProvider`, and `QueuedWork`-free background preference persistence).
- Removed synchronous main-thread `UlaqClient.syncLogging()` from `UlaqPlugin.onAttachedToEngine()` (`attachLifecycle` now syncs logging asynchronously).
- Documented Android native background handling vs iOS-only `FirebaseMessaging.onBackgroundMessage` usage so host apps avoid redundant background `FlutterEngine` cold starts.

## 1.3.0

- **Breaking (Model Naming):** Prefixed public models with `Ulaq*` (`UlaqInboxItem`, `UlaqInboxNotification`, `UlaqNotificationStatus`) to prevent symbol collisions with host apps.
- **Silent Notification Recall:** Added `Ulaq.cancelNotification(nid)`, `Ulaq.isRecallMessage(message)`, and `Ulaq.onBackgroundMessage(message)` backed by `io.ulaq:ulaq-android:1.3.0` and `UlaqCore 1.3.0`.
- **Built-in Foreground Notifications:** Added `UlaqForegroundOptions`, `Ulaq.setForegroundOptions(options)`, and `Ulaq.setShowForegroundNotifications(enabled)` with parity across Android and iOS.
- **Security Hardening:** Upgraded native Android (`1.3.0`) and iOS (`1.3.0`) bridges with aligned `nid` validation (`^[A-Za-z0-9._:-]{1,128}$`), HTTPS-only bounded image downloads, and reserved intent extra filtering.

## 1.2.0

- **Zero-boilerplate automatic open tracking (non-destructive):** Removed `FirebaseMessaging.instance.getInitialMessage()` from `Ulaq.attach()` so host apps never lose cold-start deep links regardless of call order.
- **Native open hooks:** Added `ActivityAware` / `NewIntentListener` (`UlaqClient.handleNotificationIntent` via `io.ulaq:ulaq-android:1.2.0`) on Android and `FlutterPlugin` application, `UISceneDelegate`, and `UNUserNotificationCenterDelegate` hooks (`UlaqCore 1.2.0`) on iOS — automatically tracking cold-start, warm-start, and `flutter_local_notifications` JSON payload taps.
- **48-hour client-side receipt deduplication:** Native `UlaqClient` deduplicates `delivered` and `opened` receipts across all lifecycle, NSE, and Dart hooks for 48 hours.
- **Low Power Mode–aware iOS NSE jitter:** Upgraded vendored & SPM `UlaqCore` to `1.2.0` (`0s` jitter in Low Power Mode).

## 1.1.1

- Accepted 11-character legacy Android Firebase Instance IDs alongside 22-character FIDs in `Ulaq.isFid()` and native bridges (`io.ulaq:ulaq-android:1.1.1` / `UlaqCore 1.1.1`).

## 1.1.0

- Upgraded `firebase_messaging` requirement to `>=17.0.0 <18.0.0` with full **Firebase Installation ID (FID)** registration support (`register()`, `unregister()`, `onRegistered`, `onUnregistered`).
- Enables **Firebase Installation ID (FID)** registration by default on Android via manifest merge (`firebase_messaging_installation_id_enabled = true`) and auto-detects `FirebaseMessagingInstallationIdEnabled` from `ios/Runner/Info.plist` (with automatic legacy fallback and optional `useFid` override in `Ulaq.init()`).
- Added `Ulaq.syncRegistration()`, `Ulaq.syncFid()`, `Ulaq.unregister()`, `Ulaq.isFid()`, `Ulaq.isFidEnabled`, `Ulaq.fid`, and `Ulaq.registrationId`.
- Preserved legacy FCM token migration support (`getToken()` / `onTokenRefresh`) during Google's transition window and marked `Ulaq.syncToken()` and the `token` parameter on `hello()` / `syncRegistration()` as `@Deprecated`.
- Added native Flutter Swift Package Manager support (`ios/ulaq/Package.swift`) with Trunk-free vendored `UlaqCore` CocoaPods fallback.

## 1.0.0

- Initial `pub.dev` release of the official `ulaq` Flutter plugin.
- Bridges directly to native `io.ulaq:ulaq-android` (Maven Central) and `UlaqCore` (CocoaPods/SPM).
- Zero git or codegen dependencies (`crypto` and `firebase_messaging` only); native OS device metadata collection.
- Supports `Ulaq.init()`, `syncToken()`, `identify()`, `logout()`, `setTestDevice()`, `receipt()`, and `inbox()`.
