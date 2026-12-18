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

  /// Enables or disables foreground notification presentation (default: `true`).
  @objc public static func setShowForegroundNotifications(_ enabled: Bool) {
    UlaqConfig.setShowForegroundNotifications(enabled)
  }

  /// True when foreground notifications should be presented (default: `true`).
  @objc public static func isShowForegroundNotifications() -> Bool {
    UlaqConfig.showForegroundNotifications()
  }

  /// Configures granular foreground notification presentation options.
  public static func setForegroundOptions(_ options: UlaqForegroundOptions) {
    UlaqConfig.setForegroundOptions(options)
  }

  /// Returns the currently persisted foreground presentation options.
  public static func foregroundOptions() -> UlaqForegroundOptions {
    UlaqConfig.foregroundOptions()
  }

  /// True when `userInfo` is an Ulaq silent recall (`ulaq_action = "cancel"`) push.
  @objc public static func isRecallNotification(_ userInfo: [AnyHashable: Any]) -> Bool {
    UlaqClient.isCancelAction(userInfo)
  }

  /// Removes matching delivered notifications from Notification Center by
  /// `tag` (`apns-collapse-id` / `UNNotificationRequest.identifier`) and/or `nid`.
  @objc public static func cancelNotification(
    tag: String? = nil,
    nid: String? = nil,
    completion: (() -> Void)? = nil
  ) {
    let cleanTag = tag?.trimmingCharacters(in: .whitespacesAndNewlines)
    let effectiveTag = (cleanTag?.isEmpty == false) ? cleanTag : nil
    let cleanNid = nid?.trimmingCharacters(in: .whitespacesAndNewlines)
    let effectiveNid = (cleanNid?.isEmpty == false) ? cleanNid : nil

    guard effectiveTag != nil || effectiveNid != nil else {
      completion?()
      return
    }

    #if canImport(UserNotifications)
    let center = UNUserNotificationCenter.current()
    if let effectiveTag {
      // APNs assigns `apns-collapse-id` as `UNNotificationRequest.identifier`.
      center.removeDeliveredNotifications(withIdentifiers: [effectiveTag])
    }

    center.getDeliveredNotifications { delivered in
      var matchingIds = [String]()
      for notification in delivered {
        let reqId = notification.request.identifier
        let tagMatches = effectiveTag != nil && reqId == effectiveTag
        let nidMatches = effectiveNid != nil &&
          UlaqClient.extractNid(from: notification.request.content.userInfo) == effectiveNid
        if tagMatches || nidMatches {
          matchingIds.append(reqId)
        }
      }
      if !matchingIds.isEmpty {
        center.removeDeliveredNotifications(withIdentifiers: matchingIds)
      }
      UlaqLog.d("cancelNotification tag=\(effectiveTag ?? "nil") nid=\(effectiveNid ?? "nil") removed=\(matchingIds.count)")
      completion?()
    }
    #else
    completion?()
    #endif
  }

  /// Handles an incoming silent/background push notification
  /// (`application(_:didReceiveRemoteNotification:fetchCompletionHandler:)`).
  ///
  /// Returns `true` when `userInfo` is an Ulaq recall (`ulaq_action = "cancel"`)
  /// command, removes matching delivered notifications, and invokes `completion`.
  /// Returns `false` for normal pushes (does not invoke `completion`).
  @discardableResult
  @objc public static func handleBackgroundNotification(
    _ userInfo: [AnyHashable: Any],
    completion: (() -> Void)? = nil
  ) -> Bool {
    UlaqConfig.syncLogging()
    guard UlaqClient.isCancelAction(userInfo) else {
      return false
    }
    let target = UlaqClient.parseCancelTarget(from: userInfo)
    UlaqLog.d("handleBackgroundNotification recall tag=\(target.tag ?? "nil") nid=\(target.nid ?? "nil")")
    cancelNotification(tag: target.tag, nid: target.nid, completion: completion)
    return true
  }

  /// Posts delivered when `userInfo` carries `nid` (top-level or under `data`).
  /// If `userInfo` is an Ulaq recall command, cancels the matching notification
  /// instead of posting a delivered receipt.
  /// Call `contentHandler` inside [completion] so iOS keeps the NSE alive.
  @objc public static func handleNotification(
    _ userInfo: [AnyHashable: Any],
    completion: (() -> Void)? = nil
  ) {
    UlaqConfig.syncLogging()
    if UlaqClient.isCancelAction(userInfo) {
      let target = UlaqClient.parseCancelTarget(from: userInfo)
      UlaqLog.d("NSE handleNotification recall tag=\(target.tag ?? "nil") nid=\(target.nid ?? "nil")")
      cancelNotification(tag: target.tag, nid: target.nid, completion: completion)
      return
    }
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
  /// Recommended `UNNotificationPresentationOptions` for foreground pushes
  /// inside `userNotificationCenter(_:willPresent:withCompletionHandler:)`.
  ///
  /// Returns `[]` for Ulaq recall commands or when foreground display is
  /// disabled via `setShowForegroundNotifications(false)`.
  public static func foregroundPresentationOptions(
    for userInfo: [AnyHashable: Any]? = nil
  ) -> UNNotificationPresentationOptions {
    if let userInfo, UlaqClient.isCancelAction(userInfo) {
      return []
    }
    let opts = UlaqConfig.foregroundOptions()
    guard opts.enabled else {
      return []
    }
    var result: UNNotificationPresentationOptions = []
    if opts.alert {
      if #available(iOS 14.0, macOS 11.0, *) {
        result.insert([.banner, .list])
      } else {
        result.insert(.alert)
      }
    }
    if opts.sound {
      result.insert(.sound)
    }
    if opts.badge {
      result.insert(.badge)
    }
    return result
  }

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
