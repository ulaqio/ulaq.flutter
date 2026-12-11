# Changelog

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
