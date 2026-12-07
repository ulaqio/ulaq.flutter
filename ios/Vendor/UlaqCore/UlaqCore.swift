import Foundation

/// Public entry for native iOS hosts and Notification Service Extensions.
@objc public class UlaqCore: NSObject {
  @discardableResult
  @objc public static func configure(
    projectId: String,
    statsKey: String,
    isTestDevice: Bool = false,
    userId: String? = nil,
    enableLogs: Bool = false,
    token: String? = nil
  ) -> String {
    let pid = projectId.trimmingCharacters(in: .whitespacesAndNewlines)
    let key = statsKey.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !pid.isEmpty, !key.isEmpty else {
      UlaqLog.w("configure skip: projectId and statsKey required")
      return ""
    }

    UlaqConfig.save(projectId: pid, statsKey: key)
    UlaqConfig.setTestDevice(isTestDevice)
    if let uid = userId?.trimmingCharacters(in: .whitespacesAndNewlines), !uid.isEmpty {
      UlaqConfig.setUserId(uid)
    }
    UlaqConfig.setEnableLogs(enableLogs)
    let id = UlaqConfig.resolveClientId()
    UlaqLog.d("configure ok projectId=\(pid) clientId=\(id) isTestDevice=\(isTestDevice)")
    UlaqClient.hello(token: token, isTestDevice: isTestDevice, userId: userId)
    return id
  }

  @objc public static func identify(_ userId: String) {
    UlaqClient.identify(userId)
  }

  @objc public static func logout() {
    UlaqClient.logout()
  }

  @objc public static func userId() -> String? {
    UlaqClient.userId()
  }

  @objc public static func setTestDevice(_ enabled: Bool) {
    UlaqClient.setTestDevice(enabled)
  }

  @objc public static func isTestDevice() -> Bool {
    UlaqClient.isTestDevice()
  }

  @objc public static func clientId() -> String {
    UlaqConfig.resolveClientId()
  }

  /// Posts delivered when `userInfo` carries `nid` (top-level or under `data`).
  /// Call `contentHandler` inside [completion] so iOS keeps the NSE alive.
  @objc public static func handleNotification(
    _ userInfo: [AnyHashable: Any],
    completion: (() -> Void)? = nil
  ) {
    UlaqConfig.syncLogging()
    UlaqLog.d("NSE handleNotification")
    UlaqClient.receipt(
      fromUserInfo: userInfo,
      status: UlaqClient.statusDelivered,
      completion: completion
    )
  }

  /// Posts opened when `userInfo` carries `nid`.
  @objc public static func handleOpened(
    _ userInfo: [AnyHashable: Any],
    completion: (() -> Void)? = nil
  ) {
    UlaqConfig.syncLogging()
    UlaqLog.d("NSE handleOpened")
    UlaqClient.receipt(
      fromUserInfo: userInfo,
      status: UlaqClient.statusOpened,
      completion: completion
    )
  }
}
