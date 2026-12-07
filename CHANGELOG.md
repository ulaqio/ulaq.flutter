# Changelog

## 1.0.0

- Initial `pub.dev` release of the official `ulaq` Flutter plugin.
- Bridges directly to native `io.ulaq:ulaq-android` (Maven Central) and `UlaqCore` (CocoaPods/SPM).
- Zero git or codegen dependencies (`crypto` and `firebase_messaging` only); native OS device metadata collection.
- Supports `Ulaq.init()`, `syncToken()`, `identify()`, `logout()`, `setTestDevice()`, `receipt()`, and `inbox()`.
