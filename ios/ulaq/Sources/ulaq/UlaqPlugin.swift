import Flutter
import UIKit
#if canImport(UlaqCore)
import UlaqCore
#endif

/// Flutter MethodChannel bridge to the official `UlaqCore` iOS SDK.
public class UlaqPlugin: NSObject, FlutterPlugin {
  public static func register(with registrar: FlutterPluginRegistrar) {
    let channel = FlutterMethodChannel(
      name: "ulaq",
      binaryMessenger: registrar.messenger()
    )
    let instance = UlaqPlugin()
    registrar.addMethodCallDelegate(instance, channel: channel)
    UlaqConfig.syncLogging()
    UlaqLog.d("plugin registered")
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

  private func stringArg(_ args: [String: Any], _ key: String) -> String? {
    guard let value = args[key] as? String else { return nil }
    let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
    return trimmed.isEmpty ? nil : trimmed
  }
}
