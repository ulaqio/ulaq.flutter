# Ulaq Flutter SDK

[![CI](https://github.com/ulaqio/ulaq.flutter/actions/workflows/ci.yml/badge.svg)](https://github.com/ulaqio/ulaq.flutter/actions/workflows/ci.yml)
[![pub package](https://img.shields.io/pub/v/ulaq.svg)](https://pub.dev/packages/ulaq)
[![Flutter](https://img.shields.io/badge/Flutter-3.24%2B-0ea5e9)](https://flutter.dev)
[![License: MIT](https://img.shields.io/badge/license-MIT-zinc)](LICENSE)

Official Flutter plugin for **[Ulaq](https://ulaq.io)** — a self-managed Firebase Cloud Messaging (FCM) push control plane with zero vendor lock-in.

[Website](https://ulaq.io) · [Documentation](https://docs.ulaq.io) · [Live API Playground](https://playground.ulaq.io) · [Android SDK](https://github.com/ulaqio/ulaq.android) · [iOS SDK](https://github.com/ulaqio/ulaq.ios) · [Web SDK](https://github.com/ulaqio/ulaq.web)

---

## Features

- **Native Speed & Reliability:** Bridges directly to the official [`io.ulaq:ulaq-android`](https://github.com/ulaqio/ulaq.android) (Maven Central) and [`UlaqCore`](https://github.com/ulaqio/ulaq.ios) (CocoaPods / SPM) native SDKs.
- **Minimal Footprint:** Only `crypto` and `firebase_messaging` dependencies — zero code generation, zero `freezed` conflicts, and zero git dependencies.
- **Automatic Receipts:** Android background delivery receipts via native `UlaqMessagingReceiver`; iOS foreground & tap receipts out of the box + optional NSE for terminated delivery receipts.
- **Multi-Device `userId` Fan-out:** Call `Ulaq.identify()` on login and `Ulaq.logout()` on sign-out.
- **7-Day Device Inbox:** Fetch recent notifications delivered to this installation via HMAC-signed `Ulaq.inbox()`.
- **QA Test Devices:** Pass `isTestDevice: kDebugMode` to target developer phones in one click from the Ulaq Console.

---

## Installation

Add `ulaq` alongside `firebase_core` and `firebase_messaging`:

```bash
flutter pub add firebase_core firebase_messaging ulaq
```

Or in `pubspec.yaml`:

```yaml
dependencies:
  firebase_core: ^3.12.0
  firebase_messaging: ^15.2.0
  ulaq: ^1.0.0
```

> **Prerequisite:** Configure Firebase (`google-services.json` and `GoogleService-Info.plist`) for the same Firebase project whose Service Account JSON you uploaded in [ulaq.io](https://ulaq.io).

---

## Quickstart

### 1. Initialize & Sync FCM Token

Find your **Project ID (PID)** under *Settings* and your **Stats Key** under *Keys → Stats Keys* in [ulaq.io](https://ulaq.io).

```dart
import 'dart:async';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:ulaq/ulaq.dart';

Future<void> initPush() async {
  await Firebase.initializeApp();

  // 1. Initialize Ulaq SDK (collects device metadata natively, posts /hi,
  //    and attaches foreground + tap receipt listeners automatically)
  await Ulaq.init(
    projectId: 'YOUR_PROJECT_ID',
    statsKey: 'YOUR_STATS_KEY',
    isTestDevice: kDebugMode,
  );

  // 2. Request notification permission (required on iOS & Android 13+)
  await FirebaseMessaging.instance.requestPermission();

  // 3. Sync current FCM token & subscribe to refresh events
  final token = await FirebaseMessaging.instance.getToken();
  if (token != null) {
    unawaited(Ulaq.syncToken(token: token));
  }
  FirebaseMessaging.instance.onTokenRefresh.listen((newToken) {
    unawaited(Ulaq.syncToken(token: newToken));
  });

  // 4. Subscribe to topics via FCM
  await FirebaseMessaging.instance.subscribeToTopic('news');
}
```

### 2. Multi-Device User Targeting (`userId`)

```dart
// Bind after user sign-in — sends targeting userId: "user_42" reach all active devices
await Ulaq.identify('user_42');

// Unlink on user sign-out — stops personal userId pushes while keeping clientId/topics
await Ulaq.logout();
```

### 3. Device Inbox (Last 7 Days)

```dart
final List<InboxItem> items = await Ulaq.inbox();
for (final item in items) {
  debugPrint('${item.nid}: ${item.notification?.title} (${item.sentAt})');
}
```

### 4. Manual Open Receipt (Custom Local Notifications)

If you render your own local notification while the app is in the foreground (e.g. via `flutter_local_notifications`), report the opened receipt on tap:

```dart
unawaited(Ulaq.receipt(nid: nid, status: NotificationStatus.opened));
```

---

## iOS Terminated Background Delivered Receipts (Optional NSE)

Without a Notification Service Extension, iOS still reports **opened** and **foreground delivered** receipts automatically. To also count **delivered** while the app is terminated:

1. In Xcode, add the **App Groups** capability to **both** `Runner` and your Notification Service Extension target using the exact identifier **`group.<mainBundleId>`** (e.g. `com.example.app` → `group.com.example.app`).
2. Add **`UlaqCore`** to your Notification Service Extension target via **Swift Package Manager** (`https://github.com/ulaqio/ulaq.ios`, version `1.0.0`), or for legacy CocoaPods in `ios/Podfile`:

```ruby
target 'NotificationService' do
  use_frameworks!
  pod 'UlaqCore', :git => 'https://github.com/ulaqio/ulaq.ios.git', :tag => '1.0.0'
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

| Method | Description |
|---|---|
| `Ulaq.init(projectId:, statsKey:, ...)` | Initializes native SDK, posts `/hi`, attaches FCM listeners. |
| `Ulaq.syncToken({token})` | Syncs current or provided FCM token with Ulaq. |
| `Ulaq.identify(userId)` | Binds this device to `userId` (1..128 chars) for multi-device fan-out. |
| `Ulaq.logout()` | Unlinks the bound `userId` from this device. |
| `Ulaq.inbox()` | Returns `List<InboxItem>` delivered to this install over the last 7 days. |
| `Ulaq.receipt(nid:, status:)` | Sends `NotificationStatus.delivered` (`1`) or `NotificationStatus.opened` (`2`). |
| `Ulaq.setTestDevice(enabled:)` | Toggles QA test-device grouping in Ulaq Console. |
| `Ulaq.getClientId()` | Returns the persistent lowercase install UUID. |
| `Ulaq.getUserId()` | Returns the currently bound `userId`, or `null`. |

---

## Related Links

- **Documentation:** [https://docs.ulaq.io](https://docs.ulaq.io)
- **Live API Playground:** [https://playground.ulaq.io](https://playground.ulaq.io)
- **Console:** [https://ulaq.io](https://ulaq.io)
- **Other Official SDKs:** [Android](https://github.com/ulaqio/ulaq.android) · [iOS](https://github.com/ulaqio/ulaq.ios) · [Web](https://github.com/ulaqio/ulaq.web)

## License

MIT © [Ulaq](https://ulaq.io)
