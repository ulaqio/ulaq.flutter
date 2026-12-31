# Ulaq Flutter SDK

[![CI](https://github.com/ulaqio/ulaq.flutter/actions/workflows/ci.yml/badge.svg)](https://github.com/ulaqio/ulaq.flutter/actions/workflows/ci.yml)
[![pub package](https://img.shields.io/pub/v/ulaq.svg)](https://pub.dev/packages/ulaq)
[![Flutter](https://img.shields.io/badge/Flutter-3.24%2B-0ea5e9)](https://flutter.dev)
[![License: MIT](https://img.shields.io/badge/license-MIT-zinc)](LICENSE)

Official Flutter plugin for **[Ulaq](https://ulaq.io)** — a self-managed Firebase Cloud Messaging (FCM) push control plane with zero vendor lock-in.

[Website](https://ulaq.io) · [Documentation](https://docs.ulaq.io) · [Live API Playground](https://playground.ulaq.io) · [Android SDK](https://github.com/ulaqio/ulaq.android) · [iOS SDK](https://github.com/ulaqio/ulaq.ios) · [Web SDK](https://github.com/ulaqio/ulaq.web)

---

## Features

- **Native Speed & Reliability:** Bridges directly to the official [`io.ulaq:ulaq-android`](https://github.com/ulaqio/ulaq.android) (Maven Central) and [`UlaqCore`](https://github.com/ulaqio/ulaq.ios) (native Flutter Swift Package Manager + Trunk-free vendored CocoaPods fallback with `PrivacyInfo.xcprivacy`).
- **Minimal Footprint:** Only `crypto` and `firebase_messaging` (`>=17.0.0 <18.0.0`) dependencies — zero code generation, zero `freezed` conflicts, and zero git dependencies.
- **FCM FID + Legacy Token Migration Support:** Automatically detects native Firebase Installation ID (FID) mode (`register()` / `onRegistered` / `onUnregistered`) and seamlessly continues supporting legacy FCM registration tokens (`getToken()` / `onTokenRefresh`) during Google's migration window.
- **Automatic Receipts:** `Ulaq.init()` registers the device (`/hi`), syncs push registration, and attaches foreground/tap receipt listeners automatically. Android background delivery receipts work via native `UlaqMessagingReceiver`; iOS supports an optional NSE for terminated delivery receipts.
- **Multi-Device `userId` Fan-out:** Call `Ulaq.identify()` on login (or pass `userId` to `Ulaq.init()`) and `Ulaq.logout()` on sign-out.
- **7-Day Device Inbox:** Fetch recent notifications delivered to this installation via HMAC-signed `Ulaq.inbox()`.
- **QA Test Devices:** Pass `isTestDevice: kDebugMode` (or toggle at runtime with `Ulaq.setTestDevice()`) to target developer phones in one click from the Ulaq Console.

---

## Requirements

- **Flutter 3.24+** · **Dart 3.5+**
- **Android:** `minSdk 24` (Android 7.0+) · Java 17
- **iOS:** iOS 15.0+ · Swift 5.9+ (SwiftPM or CocoaPods — no manual `Podfile` changes needed for `Runner`)
- **Firebase:** `firebase_messaging` `>=17.0.0 <18.0.0` (`firebase_core` `^5.2.0`)

---

## Installation

Add `ulaq` alongside `firebase_core` and `firebase_messaging`:

```bash
flutter pub add firebase_core firebase_messaging ulaq
```

Or in `pubspec.yaml`:

```yaml
dependencies:
  firebase_core: ^5.2.0
  firebase_messaging: ^17.1.0
  ulaq: ^1.3.1
```

> **Prerequisite:** Configure Firebase (`google-services.json` and `GoogleService-Info.plist`) for the same Firebase project whose Service Account JSON you uploaded in [ulaq.io](https://ulaq.io).

---

## Firebase Installation ID (FID) Mode (Default)

Firebase Messaging 17 replaces legacy registration tokens (`getToken` / `onTokenRefresh`) with **Firebase Installation IDs (FIDs)** (`register` / `onRegistered`).

- **Android (Automatic):** `ulaq` enables FID mode **by default** via Android manifest merge (`firebase_messaging_installation_id_enabled = true`) — no manual `AndroidManifest.xml` change is needed.
- **iOS (Manual `Info.plist` step required):** Apple packages cannot merge keys into your host app's `Info.plist`. Add the following key to `ios/Runner/Info.plist` to enable FID mode on iOS:

```xml
<key>FirebaseMessagingInstallationIdEnabled</key>
<true/>
```

> **Legacy migration compatibility:**
> - On **iOS**, if `FirebaseMessagingInstallationIdEnabled` is omitted, `Ulaq.init()` automatically falls back to legacy FCM tokens (`getToken` / `onTokenRefresh`) during Google's migration window.
> - On **Android**, if your app needs to stay on legacy FCM tokens temporarily, opt out in `android/app/src/main/AndroidManifest.xml`:
>
> ```xml
> <meta-data
>     android:name="firebase_messaging_installation_id_enabled"
>     android:value="false"
>     tools:replace="android:value" />
> ```

---

## Quickstart

### 1. Initialize & Sync Registration

Find your **Project ID (PID)** under *Settings* and your **Stats Key** under *Keys → Stats Keys* in [ulaq.io](https://ulaq.io).

```dart
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:ulaq/ulaq.dart';

Future<void> initPush() async {
  await Firebase.initializeApp();

  // 1. Request notification permission (required on iOS & Android 13+)
  await FirebaseMessaging.instance.requestPermission();

  // 2. Initialize Ulaq SDK (detects FID vs legacy mode, collects device
  //    metadata natively, posts /hi, and attaches receipt + registration listeners)
  await Ulaq.init(
    projectId: 'YOUR_PROJECT_ID',
    statsKey: 'YOUR_STATS_KEY',
    isTestDevice: kDebugMode,
  );

  // 3. Subscribe to topics via FCM
  await FirebaseMessaging.instance.subscribeToTopic('news');
}
```

> **Deferred permission:** If you request notification permission after `Ulaq.init()`, call `await Ulaq.syncRegistration()` once granted (triggers `register()` in FID mode or fetches the token in legacy mode).

### 2. Multi-Device User Targeting (`userId`)

```dart
// Bind after user sign-in — sends targeting userId: "user_42" reach all active devices
await Ulaq.identify('user_42');

// Unlink on user sign-out — stops personal userId pushes while keeping clientId/topics
await Ulaq.logout();
```

You can also pass `userId` directly to `Ulaq.init(...)` if the user is already signed in at startup.

### 3. Device Inbox (Last 7 Days)

```dart
final List<UlaqInboxItem> items = await Ulaq.inbox();
for (final item in items) {
  debugPrint('${item.nid}: ${item.notification?.title} (${item.sentAt})');
}
```

### 4. Automatic Open Tracking (No `getInitialMessage()` Conflict)

Cold-start, warm-start, and `flutter_local_notifications` (JSON `payload` with `nid`) taps are tracked automatically by native lifecycle hooks with 48-hour deduplication — without consuming `FirebaseMessaging.instance.getInitialMessage()`, so your router always receives initial notifications regardless of call order.

If you use a custom notification payload format without a JSON `nid`, you can still report manually:

```dart
unawaited(Ulaq.receipt(nid: nid, status: UlaqNotificationStatus.opened));
```

---

## iOS Terminated Background Delivered Receipts (Optional NSE)

Without a Notification Service Extension, iOS still reports **opened** and **foreground delivered** receipts automatically. To also count **delivered** while the app is terminated:

1. In Xcode, add the **App Groups** capability to **both** `Runner` and your Notification Service Extension target using the exact identifier **`group.<mainBundleId>`** (e.g. `com.example.app` → `group.com.example.app`).
2. Add **`UlaqCore`** to your Notification Service Extension target via **Swift Package Manager** (`https://github.com/ulaqio/ulaq.ios`, version `1.3.0`), or for legacy CocoaPods in `ios/Podfile`:

```ruby
target 'NotificationService' do
  use_frameworks!
  pod 'UlaqCore', :git => 'https://github.com/ulaqio/ulaq.ios.git', :tag => '1.3.0'
end
```

3. Forward incoming payloads in `NotificationService.swift`:

```swift
import UserNotifications
import UlaqCore

final class NotificationService: UNNotificationServiceExtension {
  override func didReceive(
    _ request: UNNotificationRequest,
    withContentHandler contentHandler: @escaping (UNNotificationContent) -> Void
  ) {
    let bestAttempt = (request.content.mutableCopy() as? UNMutableNotificationContent)
      ?? request.content

    UlaqCore.handleNotification(request.content.userInfo) {
      contentHandler(bestAttempt)
    }
  }
}
```

---

## API Reference

| Member | Description |
|---|---|
| `Ulaq.init({required projectId, required statsKey, isTestDevice, userId, enableLogs, sendBaseUrl, useFid})` | Persists credentials natively, detects FID vs legacy mode, posts `/hi`, and attaches receipt & registration listeners. |
| `Ulaq.syncRegistration({fid, token})` | Syncs an explicit FID/legacy token or auto-resolves via `register()` (FID mode) / legacy token. |
| `Ulaq.syncFid({fid})` | Syncs an explicit Firebase Installation ID or calls `FirebaseMessaging.instance.register()`. |
| `Ulaq.unregister()` | Calls `FirebaseMessaging.instance.unregister()` and clears cached registration state. |
| `Ulaq.hello({fid, token})` | Posts device hello (`/hi`) with current metadata and optional FID / legacy token. |
| `Ulaq.syncToken({token})` *(deprecated)* | Legacy alias for `Ulaq.syncRegistration()` kept for FCM token migration compatibility. |
| `Ulaq.identify(userId)` | Binds this device to `userId` (1..128 chars) for multi-device fan-out and syncs `/hi`. |
| `Ulaq.logout()` | Unlinks the bound `userId` from this device and syncs `/hi`. |
| `Ulaq.inbox()` | Returns `List<UlaqInboxItem>` delivered to this install over the last 7 days. |
| `Ulaq.receipt({required nid, required status})` | Sends `UlaqNotificationStatus.delivered` (`1`) or `UlaqNotificationStatus.opened` (`2`). |
| `Ulaq.setTestDevice({required enabled})` | Toggles QA test-device grouping in Ulaq Console and syncs `/hi`. |
| `Ulaq.onBackgroundMessage(message)` | Optional Dart handler for `FirebaseMessaging.onBackgroundMessage` (register on iOS only unless your app needs custom Dart background work — Android `UlaqMessagingReceiver` already handles receipts and recall natively without booting a background `FlutterEngine`). |
| `Ulaq.attach()` | Attaches FCM listeners manually (called automatically by `Ulaq.init()`). |
| `Ulaq.isFid(value)` | Returns `true` when `value` matches the 22-character Firebase Installation ID format. |
| `Ulaq.getClientId()` / `Ulaq.clientId` | Retrieves persistent lowercase install UUID (async from native / sync cached after `init`). |
| `Ulaq.getUserId()` / `Ulaq.userId` | Retrieves currently bound `userId`, or `null` (async from native / sync cached). |
| `Ulaq.fid` / `Ulaq.registrationId` | Cached FID / latest active push registration identifier in this isolate. |
| `Ulaq.isInitialized` / `Ulaq.isTestDevice` / `Ulaq.isFidEnabled` | Synchronous state getters for this isolate. |

---

## Debugging

Verbose logging defaults to `kDebugMode` and can be overridden via `Ulaq.init(..., enableLogs: true)`. On Android, filter logs with:

```bash
adb logcat -s Ulaq
```

---

## Related Links

- **Documentation:** [https://docs.ulaq.io](https://docs.ulaq.io)
- **Live API Playground:** [https://playground.ulaq.io](https://playground.ulaq.io)
- **Console:** [https://ulaq.io](https://ulaq.io)
- **Other Official SDKs:** [Android](https://github.com/ulaqio/ulaq.android) · [iOS](https://github.com/ulaqio/ulaq.ios) · [Web](https://github.com/ulaqio/ulaq.web)

## License

MIT © [Ulaq](https://ulaq.io)
