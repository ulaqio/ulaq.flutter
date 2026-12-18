import Foundation

/// Granular foreground notification presentation options for iOS.
public struct UlaqForegroundOptions: Equatable, Sendable {
  public let enabled: Bool
  public let alert: Bool
  public let sound: Bool
  public let badge: Bool

  public init(
    enabled: Bool = true,
    alert: Bool = true,
    sound: Bool = true,
    badge: Bool = true
  ) {
    self.enabled = enabled
    self.alert = alert
    self.sound = sound
    self.badge = badge
  }
}

/// Device metadata included on `/hi` registration requests.
public struct UlaqDeviceFields {
  public let isEmulator: Bool
  public let debugMode: Bool
  public let appVersionCode: String
  public let osVersion: String
  public let appVersion: String
  public let brand: String
  public let model: String

  public init(
    isEmulator: Bool,
    debugMode: Bool,
    appVersionCode: String,
    osVersion: String,
    appVersion: String,
    brand: String,
    model: String
  ) {
    self.isEmulator = isEmulator
    self.debugMode = debugMode
    self.appVersionCode = appVersionCode
    self.osVersion = osVersion
    self.appVersion = appVersion
    self.brand = brand
    self.model = model
  }
}

/// Persists project credentials, install id, and native device fields.
/// Uses shared App Group (`group.<mainBundleId>`) when configured for NSE support.
public enum UlaqConfig {
  public static let projectIdKey = "ulaq.project_id"
  public static let statsKeyKey = "ulaq.stats_key"
  public static let clientIdKey = "ulaq.clientId"
  public static let isEmulatorKey = "ulaq.is_emulator"
  public static let debugModeKey = "ulaq.debug_mode"
  public static let appVersionCodeKey = "ulaq.app_version_code"
  public static let osVersionKey = "ulaq.os_version"
  public static let appVersionKey = "ulaq.app_version"
  public static let brandKey = "ulaq.brand"
  public static let modelKey = "ulaq.model"
  public static let isTestDeviceKey = "ulaq.is_test_device"
  public static let userIdKey = "ulaq.user_id"
  public static let userIdClearedKey = "ulaq.user_id_cleared"
  public static let registrationKey = "ulaq.registration"
  public static let enableLogsKey = "ulaq.enable_logs"
  public static let showForegroundNotificationsKey = "ulaq.show_foreground_notifications"
  public static let foregroundAlertKey = "ulaq.foreground_alert"
  public static let foregroundSoundKey = "ulaq.foreground_sound"
  public static let foregroundBadgeKey = "ulaq.foreground_badge"
  public static let helloHashKey = "ulaq.hello_hash"
  public static let helloSentAtKey = "ulaq.hello_sent_at"
  /// 24-hour TTL for unchanged device hello payloads.
  public static let helloTtl: TimeInterval = 24 * 60 * 60
  public static let defaultBaseUrl = "https://stats.ulaq.io"

  /// SDK version (keep aligned with VERSION).
  public static let sdkVersion = "1.3.0"

  public static func defaults() -> UserDefaults {
    guard let suiteName = resolveAppGroupId(),
          let suite = UserDefaults(suiteName: suiteName) else {
      return .standard
    }

    if !isExtension {
      copyMissingKeys(from: .standard, to: suite)
    }

    return suite
  }

  /// True inside a Notification Service Extension (`.appex`).
  private static var isExtension: Bool {
    Bundle.main.bundleURL.pathExtension == "appex"
  }

  private static func copyMissingKeys(from source: UserDefaults, to suite: UserDefaults) {
    let keys = [
      projectIdKey,
      statsKeyKey,
      clientIdKey,
      isEmulatorKey,
      debugModeKey,
      appVersionCodeKey,
      osVersionKey,
      appVersionKey,
      brandKey,
      modelKey,
      isTestDeviceKey,
      userIdKey,
      userIdClearedKey,
      enableLogsKey,
      showForegroundNotificationsKey,
      foregroundAlertKey,
      foregroundSoundKey,
      foregroundBadgeKey,
      helloHashKey,
      helloSentAtKey,
      sentReceiptsKey,
    ]
    var changed = false

    for key in keys {
      if suite.object(forKey: key) != nil { continue }
      guard let value = source.object(forKey: key) else { continue }
      suite.set(value, forKey: key)
      changed = true
    }

    if changed {
      suite.synchronize()
    }
  }

  /// App Group id is always `group.<mainBundleId>`.
  public static func resolveAppGroupId() -> String? {
    guard let mainBundleId = mainAppBundleIdentifier() else { return nil }
    return "group.\(mainBundleId)"
  }

  /// Main app bundle id. Inside an appex, drops the last bundle component.
  public static func mainAppBundleIdentifier() -> String? {
    guard let bundleId = Bundle.main.bundleIdentifier else { return nil }
    if Bundle.main.bundleURL.pathExtension == "appex" {
      let parts = bundleId.split(separator: ".")
      if parts.count > 1 {
        return parts.dropLast().joined(separator: ".")
      }
    }
    return bundleId
  }

  public static func save(projectId: String, statsKey: String) {
    let store = defaults()
    store.set(projectId, forKey: projectIdKey)
    store.set(statsKey, forKey: statsKeyKey)
  }

  public static func setTestDevice(_ enabled: Bool) {
    defaults().set(enabled, forKey: isTestDeviceKey)
  }

  public static func isTestDevice() -> Bool {
    defaults().bool(forKey: isTestDeviceKey)
  }

  public static func setUserId(_ userId: String) {
    let trimmedValue = userId.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !trimmedValue.isEmpty else {
      clearUserId()
      return
    }
    let bounded = String(trimmedValue.prefix(128))
    let store = defaults()
    store.set(bounded, forKey: userIdKey)
    store.set(false, forKey: userIdClearedKey)
  }

  public static func clearUserId() {
    let store = defaults()
    store.removeObject(forKey: userIdKey)
    store.set(true, forKey: userIdClearedKey)
  }

  public static func userId() -> String? {
    trimmed(defaults().string(forKey: userIdKey))
  }

  public static func isUserIdCleared() -> Bool {
    defaults().bool(forKey: userIdClearedKey)
  }

  public static func setRegistration(_ value: String) {
    guard let clean = trimmed(value) else { return }
    defaults().set(clean, forKey: registrationKey)
  }

  public static func clearRegistration() {
    defaults().removeObject(forKey: registrationKey)
  }

  public static func registration() -> String? {
    trimmed(defaults().string(forKey: registrationKey))
  }

  public static func setEnableLogs(_ enabled: Bool) {
    let store = defaults()
    store.set(enabled, forKey: enableLogsKey)
    store.synchronize()
    UlaqLog.enabled = enabled
  }

  public static func syncLogging() {
    UlaqLog.enabled = defaults().bool(forKey: enableLogsKey)
  }

  public static func setShowForegroundNotifications(_ enabled: Bool) {
    let store = defaults()
    store.set(enabled, forKey: showForegroundNotificationsKey)
    store.synchronize()
  }

  /// True when foreground notifications should be displayed (default: `true`).
  public static func showForegroundNotifications() -> Bool {
    let store = defaults()
    guard store.object(forKey: showForegroundNotificationsKey) != nil else {
      return true
    }
    return store.bool(forKey: showForegroundNotificationsKey)
  }

  public static func setForegroundOptions(_ options: UlaqForegroundOptions) {
    let store = defaults()
    store.set(options.enabled, forKey: showForegroundNotificationsKey)
    store.set(options.alert, forKey: foregroundAlertKey)
    store.set(options.sound, forKey: foregroundSoundKey)
    store.set(options.badge, forKey: foregroundBadgeKey)
    store.synchronize()
  }

  public static func foregroundOptions() -> UlaqForegroundOptions {
    let store = defaults()
    let enabled = store.object(forKey: showForegroundNotificationsKey) != nil
      ? store.bool(forKey: showForegroundNotificationsKey)
      : true
    let alert = store.object(forKey: foregroundAlertKey) != nil
      ? store.bool(forKey: foregroundAlertKey)
      : true
    let sound = store.object(forKey: foregroundSoundKey) != nil
      ? store.bool(forKey: foregroundSoundKey)
      : true
    let badge = store.object(forKey: foregroundBadgeKey) != nil
      ? store.bool(forKey: foregroundBadgeKey)
      : true
    return UlaqForegroundOptions(
      enabled: enabled,
      alert: alert,
      sound: sound,
      badge: badge
    )
  }

  public static let pendingQueueKey = "ulaq.pending_queue"
  public static let sentReceiptsKey = "ulaq.sent_receipts"
  private static let maxPending = 200
  private static let maxSentReceipts = 200
  private static let pendingMaxAge: TimeInterval = 48 * 60 * 60
  private static let pendingLock = NSLock()

  /// Collects device and bundle metadata directly from Apple OS APIs without UIKit.
  public static func collectNativeDeviceFields() -> UlaqDeviceFields {
    let info = Bundle.main.infoDictionary
    let appVersion = trimmed(info?["CFBundleShortVersionString"] as? String) ?? "1.0.0"
    let appVersionCode = trimmed(info?["CFBundleVersion"] as? String) ?? "1"

    let ver = ProcessInfo.processInfo.operatingSystemVersion
    let osVersion = ver.patchVersion > 0
      ? "\(ver.majorVersion).\(ver.minorVersion).\(ver.patchVersion)"
      : "\(ver.majorVersion).\(ver.minorVersion)"

    #if targetEnvironment(simulator)
    let isEmulator = true
    let model = trimmed(ProcessInfo.processInfo.environment["SIMULATOR_MODEL_IDENTIFIER"]) ?? hardwareModel()
    #else
    let isEmulator = false
    let model = hardwareModel()
    #endif

    #if DEBUG
    let debugMode = true
    #else
    let debugMode = false
    #endif

    return UlaqDeviceFields(
      isEmulator: isEmulator,
      debugMode: debugMode,
      appVersionCode: appVersionCode,
      osVersion: osVersion,
      appVersion: appVersion,
      brand: "Apple",
      model: model
    )
  }

  private static func hardwareModel() -> String {
    var sysInfo = utsname()
    uname(&sysInfo)
    let machine = withUnsafePointer(to: &sysInfo.machine) {
      $0.withMemoryRebound(to: CChar.self, capacity: 1) {
        String(validatingUTF8: $0)
      }
    }
    return trimmed(machine) ?? "iPhone"
  }

  public static func saveDeviceFields(_ fields: UlaqDeviceFields) {
    let store = defaults()
    store.set(fields.isEmulator, forKey: isEmulatorKey)
    store.set(fields.debugMode, forKey: debugModeKey)
    store.set(fields.appVersionCode, forKey: appVersionCodeKey)
    store.set(fields.osVersion, forKey: osVersionKey)
    store.set(fields.appVersion, forKey: appVersionKey)
    store.set(fields.brand, forKey: brandKey)
    store.set(fields.model, forKey: modelKey)
    store.synchronize()
  }

  /// Resolves device fields by merging native OS metadata with any persisted values.
  public static func deviceFields() -> UlaqDeviceFields {
    let native = collectNativeDeviceFields()
    let store = defaults()
    return UlaqDeviceFields(
      isEmulator: store.object(forKey: isEmulatorKey) != nil ? store.bool(forKey: isEmulatorKey) : native.isEmulator,
      debugMode: store.object(forKey: debugModeKey) != nil ? store.bool(forKey: debugModeKey) : native.debugMode,
      appVersionCode: trimmed(store.string(forKey: appVersionCodeKey)) ?? native.appVersionCode,
      osVersion: trimmed(store.string(forKey: osVersionKey)) ?? native.osVersion,
      appVersion: trimmed(store.string(forKey: appVersionKey)) ?? native.appVersion,
      brand: trimmed(store.string(forKey: brandKey)) ?? native.brand,
      model: trimmed(store.string(forKey: modelKey)) ?? native.model
    )
  }

  /// True when `(nid, status)` was already sent within the 48h dedup window.
  public static func isReceiptSent(nid: String, status: Int, now: Date = Date()) -> Bool {
    pendingLock.lock()
    defer { pendingLock.unlock() }
    return readSentReceipts(now: now)["\(nid):\(status)"] != nil
  }

  /// Atomically checks recent sent/queued receipts (48h window) and enqueues
  /// [item] only if not already recorded. Returns false on duplicate.
  public static func tryEnqueueReceipt(_ item: UlaqPending, now: Date = Date()) -> Bool {
    guard item.kind == .receipt, let nid = item.nid else { return false }
    pendingLock.lock()
    defer { pendingLock.unlock() }
    let sent = readSentReceipts(now: now)
    let receiptKey = "\(nid):\(item.status)"
    if sent[receiptKey] != nil {
      return false
    }
    let cutoff = now.addingTimeInterval(-pendingMaxAge)
    let existing = readPending().filter { $0.at > cutoff }
    if existing.contains(where: { $0.isSame(as: item) }) {
      return false
    }
    var list = existing
    list.append(item)
    if list.count > maxPending {
      list.removeFirst(list.count - maxPending)
    }
    writePending(list)
    UlaqLog.d("enqueued pending \(item.kind.rawValue) total=\(list.count)")
    return true
  }

  /// Records a receipt `(nid, status)` as completed so duplicate triggers
  /// (e.g. cold-start + delegate + manual fallback) do not re-POST within 48h.
  public static func markReceiptSent(nid: String, status: Int, at: Date = Date()) {
    pendingLock.lock()
    defer { pendingLock.unlock() }
    var sent = readSentReceipts(now: at)
    sent["\(nid):\(status)"] = at.timeIntervalSince1970
    if sent.count > maxSentReceipts {
      let newest = sent.sorted { $0.value > $1.value }.prefix(maxSentReceipts)
      sent = Dictionary(uniqueKeysWithValues: newest.map { ($0.key, $0.value) })
    }
    writeSentReceipts(sent)
  }

  public static func clearSentReceipts() {
    pendingLock.lock()
    defer { pendingLock.unlock() }
    let store = defaults()
    store.removeObject(forKey: sentReceiptsKey)
    store.synchronize()
  }

  private static func readSentReceipts(now: Date) -> [String: TimeInterval] {
    guard let data = defaults().data(forKey: sentReceiptsKey),
          let decoded = try? JSONDecoder().decode([String: TimeInterval].self, from: data) else {
      return [:]
    }
    let cutoff = now.timeIntervalSince1970 - pendingMaxAge
    return decoded.filter { $0.value > cutoff }
  }

  private static func writeSentReceipts(_ map: [String: TimeInterval]) {
    let store = defaults()
    store.set(try? JSONEncoder().encode(map), forKey: sentReceiptsKey)
    store.synchronize()
  }

  public static func enqueuePending(_ item: UlaqPending) {
    pendingLock.lock()
    defer { pendingLock.unlock() }
    let cutoff = Date().addingTimeInterval(-pendingMaxAge)
    let existing = readPending().filter { $0.at > cutoff }
    let match = existing.first { $0.isSame(as: item) }
    let merged = match != nil
      ? UlaqPending(kind: item.kind, nid: item.nid, status: item.status, token: item.token, locale: item.locale, at: match!.at)
      : item
    var list = existing.filter { !$0.isSame(as: item) }
    list.append(merged)
    if list.count > maxPending {
      list.removeFirst(list.count - maxPending)
    }
    writePending(list)
    UlaqLog.d("enqueued pending \(item.kind.rawValue) total=\(list.count)")
  }

  public static func removePending(_ item: UlaqPending) {
    pendingLock.lock()
    defer { pendingLock.unlock() }
    let cutoff = Date().addingTimeInterval(-pendingMaxAge)
    let list = readPending().filter { $0.at > cutoff && !$0.isSame(as: item) }
    writePending(list)
  }

  public static func drainPending() -> [UlaqPending] {
    pendingLock.lock()
    defer { pendingLock.unlock() }
    let cutoff = Date().addingTimeInterval(-pendingMaxAge)
    let list = readPending().filter { $0.at > cutoff }
    writePending(list)
    return list
  }

  private static func readPending() -> [UlaqPending] {
    guard let data = defaults().data(forKey: pendingQueueKey),
          let list = try? JSONDecoder().decode([UlaqPending].self, from: data) else {
      return []
    }
    return list
  }

  private static func writePending(_ list: [UlaqPending]) {
    let store = defaults()
    store.set(try? JSONEncoder().encode(list), forKey: pendingQueueKey)
    store.synchronize()
  }

  public static func projectId() -> String? {
    trimmed(defaults().string(forKey: projectIdKey))
  }

  public static func statsKey() -> String? {
    trimmed(defaults().string(forKey: statsKeyKey))
  }

  /// Fixed stats API base URL.
  public static func baseUrl() -> String {
    defaultBaseUrl
  }

  public static func resolveClientId() -> String {
    let store = defaults()
    if let existing = trimmed(store.string(forKey: clientIdKey)) {
      let lower = existing.lowercased()
      if lower != existing {
        store.set(lower, forKey: clientIdKey)
        store.synchronize()
      }
      return lower
    }

    if isExtension {
      return ""
    }

    if store !== UserDefaults.standard,
       let existingStd = trimmed(UserDefaults.standard.string(forKey: clientIdKey)) {
      let lower = existingStd.lowercased()
      store.set(lower, forKey: clientIdKey)
      store.synchronize()
      return lower
    }

    let created = UUID().uuidString.lowercased()
    store.set(created, forKey: clientIdKey)
    store.synchronize()
    return created
  }

  public static func recordHelloSent(hash: String, at: Date = Date()) {
    let store = defaults()
    store.set(hash, forKey: helloHashKey)
    store.set(at.timeIntervalSince1970, forKey: helloSentAtKey)
    store.synchronize()
  }

  public static func isHelloFresh(hash: String, now: Date = Date()) -> Bool {
    let store = defaults()
    guard let savedHash = trimmed(store.string(forKey: helloHashKey)),
          savedHash == hash else {
      return false
    }
    let sentAt = store.double(forKey: helloSentAtKey)
    guard sentAt > 0 else { return false }
    let elapsed = now.timeIntervalSince1970 - sentAt
    return elapsed >= 0 && elapsed < helloTtl
  }

  public static func isReady() -> Bool {
    projectId() != nil && statsKey() != nil
  }

  private static func trimmed(_ value: String?) -> String? {
    guard let value else { return nil }
    let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
    return trimmed.isEmpty ? nil : trimmed
  }
}

/// A hello or receipt waiting to be re-sent. `at` is when it was first queued.
public struct UlaqPending: Codable {
  public enum Kind: String, Codable {
    case hello
    case receipt
  }

  public let kind: Kind
  public var nid: String?
  public var status: Int = 0
  public var token: String?
  public var locale: String?
  public var at = Date()

  func isSame(as other: UlaqPending) -> Bool {
    guard kind == other.kind else { return false }
    return kind == .hello || (nid == other.nid && status == other.status)
  }
}
