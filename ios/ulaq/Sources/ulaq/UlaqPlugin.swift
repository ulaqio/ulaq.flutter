import Flutter
import UIKit
import UserNotifications
#if canImport(UlaqCore)
import UlaqCore
#endif

/// Flutter MethodChannel bridge to the official `UlaqCore` iOS SDK.
///
/// Registers as an application lifecycle delegate to observe cold-start and
/// warm-start notification opens non-destructively without consuming
/// `FirebaseMessaging.instance.getInitialMessage()` or taking ownership of
/// `UNUserNotificationCenterDelegate` completion handlers.
public class UlaqPlugin: NSObject, FlutterPlugin {
  public static func register(with registrar: FlutterPluginRegistrar) {
    let channel = FlutterMethodChannel(
      name: "ulaq",
      binaryMessenger: registrar.messenger()
    )
    let instance = UlaqPlugin()
    registrar.addMethodCallDelegate(instance, channel: channel)
    registrar.addApplicationDelegate(instance)
    registerSceneDelegateIfSupported(registrar: registrar, instance: instance)
    UlaqConfig.syncLogging()
    UlaqLog.d("plugin registered")
  }

  /// Registers `instance` with Flutter's `UISceneDelegate` bridge when running
  /// on Flutter 3.29+ without breaking compilation on older Flutter versions
  /// and without calling `perform(_:with:)` on a `void`-returning selector.
  private static func registerSceneDelegateIfSupported(
    registrar: FlutterPluginRegistrar,
    instance: UlaqPlugin
  ) {
    guard let obj = registrar as? NSObject else { return }
    let selector = NSSelectorFromString("addSceneDelegate:")
    guard obj.responds(to: selector), let imp = obj.method(for: selector) else { return }
    typealias AddSceneDelegateFn = @convention(c) (AnyObject, Selector, AnyObject) -> Void
    let fn = unsafeBitCast(imp, to: AddSceneDelegateFn.self)
    fn(obj, selector, instance)
  }

  @objc public func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [AnyHashable: Any] = [:]
  ) -> Bool {
    if let remote = launchOptions[UIApplication.LaunchOptionsKey.remoteNotification] as? [AnyHashable: Any] {
      UlaqCore.handleOpened(remote)
    }
    return true
  }

  @objc public func application(
    _ application: UIApplication,
    didReceiveRemoteNotification userInfo: [AnyHashable: Any],
    fetchCompletionHandler completionHandler: @escaping (UIBackgroundFetchResult) -> Void
  ) -> Bool {
    guard UlaqCore.isRecallNotification(userInfo) else {
      return false
    }
    UlaqCore.handleBackgroundNotification(userInfo) {
      completionHandler(.newData)
    }
    return true
  }

  @objc(scene:willConnectToSession:options:)
  public func scene(
    _ scene: UIScene,
    willConnectTo session: UISceneSession,
    options connectionOptions: UIScene.ConnectionOptions?
  ) -> Bool {
    if let response = connectionOptions?.notificationResponse {
      UlaqCore.handleNotificationResponse(response)
    }
    // Never consume connectionOptions so firebase_messaging, local
    // notifications, and host deep-link routing keep receiving it untouched.
    return false
  }

  @objc public func userNotificationCenter(
    _ center: UNUserNotificationCenter,
    didReceive response: UNNotificationResponse,
    withCompletionHandler completionHandler: @escaping () -> Void
  ) {
    UlaqCore.handleNotificationResponse(response)
    // Intentionally do NOT call completionHandler():
    // FlutterPluginAppLifeCycleDelegate fans this callback out to every
    // registered plugin and firebase_messaging / flutter_local_notifications
    // own completionHandler() for their notifications. Calling it twice throws
    // an iOS runtime exception.
  }

  public func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    let args = call.arguments as? [String: Any] ?? [:]
    UlaqLog.d("method \(call.method)")

    switch call.method {
    case "init":
      guard
        let projectId = stringArg(args, "projectId"),
        let statsKey = stringArg(args, "statsKey")
      else {
        UlaqLog.w("init invalid_args")
        result(
          FlutterError(
            code: "invalid_args",
            message: "projectId and statsKey required",
            details: nil
          )
        )
        return
      }

      UlaqConfig.save(projectId: projectId, statsKey: statsKey)
      let isTestDevice = args["isTestDevice"] as? Bool ?? false
      UlaqConfig.setTestDevice(isTestDevice)
      if let uid = stringArg(args, "userId") {
        UlaqConfig.setUserId(uid)
      }
      let enableLogs = args["enableLogs"] as? Bool ?? false
      UlaqConfig.setEnableLogs(enableLogs)
      if let fgMap = args["foregroundOptions"] as? [String: Any] {
        UlaqCore.setForegroundOptions(parseForegroundOptions(fgMap))
      } else if let showForeground = args["showForegroundNotifications"] as? Bool {
        UlaqCore.setShowForegroundNotifications(showForeground)
      }
      let clientId = UlaqConfig.resolveClientId()
      UlaqLog.d("init saved projectId=\(projectId) clientId=\(clientId) isTestDevice=\(isTestDevice)")
      helloFromArgs(args)
      result(clientId)

    case "hello":
      helloFromArgs(args)
      result(nil)

    case "setTestDevice":
      let enabled = args["isTestDevice"] as? Bool ?? false
      UlaqClient.setTestDevice(enabled)
      result(nil)

    case "setShowForegroundNotifications":
      let enabled = args["enabled"] as? Bool ?? true
      UlaqCore.setShowForegroundNotifications(enabled)
      result(nil)

    case "setForegroundOptions":
      UlaqCore.setForegroundOptions(parseForegroundOptions(args))
      result(nil)

    case "isShowForegroundNotifications":
      result(UlaqCore.isShowForegroundNotifications())

    case "cancelNotification":
      let tag = stringArg(args, "tag")
      let nid = stringArg(args, "nid")
      UlaqCore.cancelNotification(tag: tag, nid: nid) {
        result(nil)
      }

    case "identify":
      guard let uid = stringArg(args, "userId"), uid.count <= 128 else {
        result(
          FlutterError(
            code: "invalid_args",
            message: "userId must be 1..128 chars",
            details: nil
          )
        )
        return
      }
      UlaqClient.identify(uid)
      result(nil)

    case "logout":
      UlaqClient.logout()
      result(nil)

    case "userId":
      result(UlaqClient.userId())

    case "receipt":
      let nid = stringArg(args, "nid") ?? ""
      let status = args["status"] as? Int ?? -1
      UlaqLog.d("channel receipt nid=\(nid) status=\(status)")
      UlaqClient.receipt(nid: nid, status: status)
      result(nil)

    case "clientId":
      result(UlaqConfig.resolveClientId())

    case "isInitialized":
      result(UlaqConfig.isReady())

    case "isFidEnabled":
      let enabled = Bundle.main.object(
        forInfoDictionaryKey: "FirebaseMessagingInstallationIdEnabled"
      ) as? Bool ?? false
      result(enabled)

    default:
      result(FlutterMethodNotImplemented)
    }
  }

  private func helloFromArgs(_ args: [String: Any]) {
    UlaqClient.hello(
      token: stringArg(args, "token"),
      locale: stringArg(args, "locale"),
      debugMode: args["debugMode"] as? Bool,
      isTestDevice: args["isTestDevice"] as? Bool,
      userId: stringArg(args, "userId")
    )
  }

  private func parseForegroundOptions(_ args: [String: Any]) -> UlaqForegroundOptions {
    UlaqForegroundOptions(
      enabled: args["enabled"] as? Bool ?? true,
      alert: args["alert"] as? Bool ?? true,
      sound: args["sound"] as? Bool ?? true,
      badge: args["badge"] as? Bool ?? true
    )
  }

  private func stringArg(_ args: [String: Any], _ key: String) -> String? {
    guard let value = args[key] as? String else { return nil }
    let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
    return trimmed.isEmpty ? nil : trimmed
  }
}
