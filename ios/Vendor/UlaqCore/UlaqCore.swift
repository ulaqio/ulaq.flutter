import Foundation
#if canImport(UserNotifications)
import UserNotifications
#endif

/// Public entry for native iOS hosts and Notification Service Extensions.
@objc public class UlaqCore: NSObject {
  private static let launchObserverLock = NSLock()
  private static var launchObserverInstalled = false

  /// Observes `UIApplicationDidFinishLaunchingNotification` (Foundation-only,
  /// zero UIKit dependency) to capture cold-start remote notification opens
  /// automatically when `configure` is called early.
  private static func installLaunchObserver() {
    guard Bundle.main.bundleURL.pathExtension != "appex" else { return }
    launchObserverLock.lock()
    defer { launchObserverLock.unlock() }
    guard !launchObserverInstalled else { return }
    launchObserverInstalled = true

    NotificationCenter.default.addObserver(
      forName: Notification.Name("UIApplicationDidFinishLaunchingNotification"),
      object: nil,
      queue: nil
    ) { notification in
      if let remote = notification.userInfo?["UIApplicationLaunchOptionsRemoteNotificationKey"] as? [AnyHashable: Any] {
        handleOpened(remote)
      }
    }
  }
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

    installLaunchObserver()
    UlaqConfig.save(projectId: pid, statsKey: key)
    UlaqConfig.setTestDevice(isTestDevice)
    if let uid = userId?.trimmingCharacters(in: .whitespacesAndNewlines), !uid.isEmpty {
      UlaqConfig.setUserId(uid)
    }
    UlaqConfig.setEnableLogs(enableLogs)
    let id = UlaqConfig.resolveClientId()
    if !UlaqClient.isFidEnabled() {
      UlaqLog.w("FID mode is not enabled in Info.plist (add FirebaseMessagingInstallationIdEnabled = YES); falling back to legacy FCM token mode.")
    }
    UlaqLog.d("configure ok projectId=\(pid) clientId=\(id) isTestDevice=\(isTestDevice)")
    UlaqClient.hello(fid: nil, token: token, isTestDevice: isTestDevice, userId: userId)
    return id
  }

  /// Configures the SDK using a Firebase Installation ID (FID).
  @discardableResult
  public static func configure(
    projectId: String,
    statsKey: String,
    isTestDevice: Bool = false,
    userId: String? = nil,
    enableLogs: Bool = false,
    fid: String?
  ) -> String {
    let pid = projectId.trimmingCharacters(in: .whitespacesAndNewlines)
    let key = statsKey.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !pid.isEmpty, !key.isEmpty else {
      UlaqLog.w("configure skip: projectId and statsKey required")
      return ""
    }

    installLaunchObserver()
    UlaqConfig.save(projectId: pid, statsKey: key)
    UlaqConfig.setTestDevice(isTestDevice)
    if let uid = userId?.trimmingCharacters(in: .whitespacesAndNewlines), !uid.isEmpty {
      UlaqConfig.setUserId(uid)
    }
    UlaqConfig.setEnableLogs(enableLogs)
    let id = UlaqConfig.resolveClientId()
    if !UlaqClient.isFidEnabled() {
      UlaqLog.w("FID mode is not enabled in Info.plist (add FirebaseMessagingInstallationIdEnabled = YES); falling back to legacy FCM token mode.")
    }
    UlaqLog.d("configure ok projectId=\(pid) clientId=\(id) isTestDevice=\(isTestDevice)")
    UlaqClient.hello(fid: fid, isTestDevice: isTestDevice, userId: userId)
    return id
  }

  /// Syncs a Firebase Installation ID (FID) with Ulaq via `/hi`.
  @objc public static func syncFid(_ fid: String) {
    UlaqClient.syncFid(fid)
  }

  /// Syncs either a Firebase Installation ID (FID) or a legacy FCM registration
  /// token with Ulaq via `/hi`.
  @objc public static func syncRegistration(_ registration: String) {
    if UlaqClient.isFid(registration) {
      UlaqClient.hello(fid: registration)
    } else {
      UlaqClient.hello(token: registration)
    }
  }

  /// Syncs a legacy FCM registration token with Ulaq via `/hi`.
  @available(
    *,
    deprecated,
    message: "Use syncFid(_:) or syncRegistration(_:) instead. Kept for legacy FCM token migration compatibility."
  )
  @objc public static func syncToken(_ token: String) {
    UlaqClient.hello(token: token)
  }

  /// True when `value` matches the 22-character Firebase Installation ID format.
  @objc public static func isFid(_ value: String) -> Bool {
    UlaqClient.isFid(value)
  }

  /// True when `FirebaseMessagingInstallationIdEnabled` is `YES` in `Info.plist`.
  @objc public static func isFidEnabled() -> Bool {
    UlaqClient.isFidEnabled()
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
    UlaqLog.d("handleOpened")
    UlaqClient.receipt(
      fromUserInfo: userInfo,
      status: UlaqClient.statusOpened,
      completion: completion
    )
  }

  #if canImport(UserNotifications)
  /// Posts opened for a user tap on a notification response, explicitly
  /// ignoring swipe-away dismissals (`UNNotificationDismissActionIdentifier`).
  @objc public static func handleNotificationResponse(
    _ response: UNNotificationResponse,
    completion: (() -> Void)? = nil
  ) {
    if response.actionIdentifier == UNNotificationDismissActionIdentifier {
      UlaqLog.d("handleNotificationResponse skip: dismiss action")
      completion?()
      return
    }
    handleOpened(
      response.notification.request.content.userInfo,
      completion: completion
    )
  }
  #endif
}
