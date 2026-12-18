import Foundation

/// Native signed HTTP client for device hello and notification receipts.
///
/// Requests failing due to network issues, 408, 429, or 5xx are persisted to a disk
/// queue and retried with jittered backoff for up to 48 hours. Other 4xx answers are final.
public enum UlaqClient {
  public static let statusDelivered = 1
  public static let statusOpened = 2
  public static let actionCancel = "cancel"
  public static let keyAction = "ulaq_action"
  public static let keyCancelNid = "ulaq_cancel_nid"
  public static let keyCancelTag = "ulaq_cancel_tag"

  private static let retryDelays: [TimeInterval] = [30, 120, 600, 1800, 3600]
  private static let queue = DispatchQueue(label: "io.ulaq.sdk.client", qos: .utility)

  /// Touched only on [queue].
  private static var attempt = 0
  private static var retryScheduled = false
  private static var scheduledKeys = Set<String>()
  private static var inFlightHelloHash: String?

  private static func itemKey(_ item: UlaqPending) -> String {
    item.kind == .hello ? "hello" : "r:\(item.nid ?? ""):\(item.status)"
  }

  private static func isValidNid(_ value: String) -> Bool {
    guard !value.isEmpty, value.count <= 128, value != ".", value != ".." else { return false }
    return value.unicodeScalars.allSatisfy { scalar in
      (scalar >= "A" && scalar <= "Z") ||
      (scalar >= "a" && scalar <= "z") ||
      (scalar >= "0" && scalar <= "9") ||
      scalar == "_" ||
      scalar == "-" ||
      scalar == "." ||
      scalar == ":"
    }
  }

  private struct HttpFailure: Error {
    let code: Int
    let body: String
    let retryAfter: TimeInterval?
  }

  private final class ResponseBox: @unchecked Sendable {
    private let lock = NSLock()
    private var _error: Error?
    private var _statusCode = -1
    private var _body = ""
    private var _retryAfter: TimeInterval?

    func store(error: Error?, statusCode: Int, body: String, retryAfter: TimeInterval?) {
      lock.lock()
      defer { lock.unlock() }
      _error = error
      _statusCode = statusCode
      _body = body
      _retryAfter = retryAfter
    }

    func snapshot() -> (error: Error?, statusCode: Int, body: String, retryAfter: TimeInterval?) {
      lock.lock()
      defer { lock.unlock() }
      return (_error, _statusCode, _body, _retryAfter)
    }
  }

  public static func setTestDevice(_ enabled: Bool) {
    UlaqConfig.setTestDevice(enabled)
    if UlaqConfig.isReady() {
      hello(isTestDevice: enabled)
    }
  }

  public static func isTestDevice() -> Bool {
    UlaqConfig.isTestDevice()
  }

  public static func identify(_ userId: String) {
    let trimmedValue = userId.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !trimmedValue.isEmpty, trimmedValue.count <= 128 else {
      UlaqLog.w("identify skip: userId must be 1..128 chars")
      return
    }
    UlaqConfig.setUserId(trimmedValue)
    if UlaqConfig.isReady() {
      hello(userId: trimmedValue)
    }
  }

  public static func logout() {
    UlaqConfig.clearUserId()
    if UlaqConfig.isReady() {
      hello()
    }
  }

  public static func userId() -> String? {
    UlaqConfig.userId()
  }

  /// True when `value` matches the 22-character or legacy 11-character
  /// Firebase Installation ID (FID) format
  /// (`^(?:[A-Za-z0-9_-]{11}|[cdef][A-Za-z0-9_-]{21})$`).
  public static func isFid(_ value: String) -> Bool {
    let s = value.trimmingCharacters(in: .whitespacesAndNewlines)
    let bytes = Array(s.utf8)
    guard bytes.count == 22 || bytes.count == 11 else { return false }
    if bytes.count == 22 {
      let first = bytes[0]
      guard first == 99 || first == 100 || first == 101 || first == 102 else { return false }
    }
    for b in bytes {
      let ok =
        (b >= 65 && b <= 90) ||
        (b >= 97 && b <= 122) ||
        (b >= 48 && b <= 57) ||
        b == 95 ||
        b == 45
      if !ok { return false }
    }
    return true
  }

  /// True when `FirebaseMessagingInstallationIdEnabled` is `YES` in `Info.plist`.
  public static func isFidEnabled() -> Bool {
    Bundle.main.object(forInfoDictionaryKey: "FirebaseMessagingInstallationIdEnabled") as? Bool ?? false
  }

  /// Syncs a Firebase Installation ID (FID) with Ulaq via `/hi`.
  public static func syncFid(_ fid: String) {
    hello(fid: fid)
  }

  /// Syncs either a Firebase Installation ID (FID) or a legacy FCM registration
  /// token with Ulaq via `/hi`.
  public static func syncRegistration(fid: String? = nil, token: String? = nil) {
    hello(fid: fid, token: token)
  }

  /// Syncs a legacy FCM registration token via `/hi`.
  @available(
    *,
    deprecated,
    message: "Use syncFid(_:) or syncRegistration(fid:token:) instead. Kept for legacy FCM token migration compatibility."
  )
  public static func syncToken(_ token: String) {
    hello(token: token)
  }

  /// Posts device hello. Missing metadata fields are collected natively from iOS.
  ///
  /// Pass `fid` (recommended for Firebase Messaging 13+ FID mode) or legacy
  /// `token` during Google's migration window.
  public static func hello(
    fid: String? = nil,
    token: String? = nil,
    locale: String? = nil,
    isEmulator: Bool? = nil,
    debugMode: Bool? = nil,
    isTestDevice: Bool? = nil,
    userId: String? = nil,
    appVersionCode: String? = nil,
    osVersion: String? = nil,
    appVersion: String? = nil,
    brand: String? = nil,
    model: String? = nil
  ) {
    guard UlaqConfig.isReady() else {
      UlaqLog.w("hello skip: config not ready")
      return
    }

    if let isTestDevice {
      UlaqConfig.setTestDevice(isTestDevice)
    }
    if let userId = trimmed(userId) {
      UlaqConfig.setUserId(userId)
    }

    let native = UlaqConfig.collectNativeDeviceFields()
    UlaqConfig.saveDeviceFields(UlaqDeviceFields(
      isEmulator: isEmulator ?? native.isEmulator,
      debugMode: debugMode ?? native.debugMode,
      appVersionCode: trimmed(appVersionCode) ?? native.appVersionCode,
      osVersion: trimmed(osVersion) ?? native.osVersion,
      appVersion: trimmed(appVersion) ?? native.appVersion,
      brand: trimmed(brand) ?? native.brand,
      model: trimmed(model) ?? native.model
    ))

    let explicit = trimmed(fid) ?? trimmed(token)
    if let explicit {
      UlaqConfig.setRegistration(explicit)
    }
    let registration = explicit ?? UlaqConfig.registration()
    submit(UlaqPending(kind: .hello, token: registration, locale: trimmed(locale)))
  }

  public static func flushPending() {
    queue.async { flush() }
  }

  public static func receipt(
    nid: String,
    status: Int,
    completion: (() -> Void)? = nil
  ) {
    let trimmedNid = nid.trimmingCharacters(in: .whitespacesAndNewlines)

    guard isValidNid(trimmedNid), status == statusDelivered || status == statusOpened else {
      UlaqLog.w("receipt skip: nid='\(trimmedNid)' status=\(status)")
      completion?()
      return
    }

    let item = UlaqPending(kind: .receipt, nid: trimmedNid, status: status)

    guard UlaqConfig.tryEnqueueReceipt(item) else {
      UlaqLog.d("receipt skip: duplicate nid=\(trimmedNid) status=\(status)")
      completion?()
      return
    }

    guard UlaqConfig.isReady() else {
      UlaqLog.w("receipt queued: config not ready nid=\(trimmedNid)")
      completion?()
      return
    }

    submit(item, completion: completion, alreadyEnqueued: true)
  }

  public static func receipt(
    fromUserInfo userInfo: [AnyHashable: Any],
    status: Int,
    completion: (() -> Void)? = nil
  ) {
    let nid = extractNid(from: userInfo) ?? ""
    UlaqLog.d("receipt fromUserInfo nid=\(nid) status=\(status)")
    receipt(nid: nid, status: status, completion: completion)
  }

  /// True when `userInfo` carries an Ulaq silent recall (`ulaq_action = "cancel"`) command.
  public static func isCancelAction(_ userInfo: [AnyHashable: Any]) -> Bool {
    if let direct = trimmed(userInfo[keyAction] as? String),
       direct.caseInsensitiveCompare(actionCancel) == .orderedSame {
      return true
    }
    if let data = userInfo["data"] as? [AnyHashable: Any],
       let nested = trimmed(data[keyAction] as? String),
       nested.caseInsensitiveCompare(actionCancel) == .orderedSame {
      return true
    }
    return false
  }

  /// Extracts `(tag, nid)` from a recall `userInfo` dictionary.
  public static func parseCancelTarget(from userInfo: [AnyHashable: Any]) -> (tag: String?, nid: String?) {
    let data = userInfo["data"] as? [AnyHashable: Any]
    let tag = trimmed(userInfo[keyCancelTag] as? String)
      ?? trimmed(data?[keyCancelTag] as? String)
    let nid = trimmed(userInfo[keyCancelNid] as? String)
      ?? trimmed(data?[keyCancelNid] as? String)
      ?? extractNid(from: userInfo)
    return (tag, nid)
  }

  /// Extracts a valid `nid` from APNs/FCM `userInfo` (`nid`, `data.nid`, or
  /// JSON `payload` used by local notification plugins).
  internal static func extractNid(from userInfo: [AnyHashable: Any]) -> String? {
    if let direct = trimmed(userInfo["nid"] as? String), isValidNid(direct) {
      return direct
    }
    if let data = userInfo["data"] as? [AnyHashable: Any],
       let nested = trimmed(data["nid"] as? String),
       isValidNid(nested) {
      return nested
    }
    if let payload = trimmed(userInfo["payload"] as? String),
       payload.hasPrefix("{"),
       let raw = payload.data(using: .utf8),
       let json = try? JSONSerialization.jsonObject(with: raw) as? [String: Any] {
      if let direct = trimmed(json["nid"] as? String), isValidNid(direct) {
        return direct
      }
      if let data = json["data"] as? [String: Any],
         let nested = trimmed(data["nid"] as? String),
         isValidNid(nested) {
        return nested
      }
    }
    return nil
  }

  private static func trimmed(_ value: String?) -> String? {
    guard let value else { return nil }
    let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
    return trimmed.isEmpty ? nil : trimmed
  }

  private static func helloFingerprint(_ item: UlaqPending) -> String? {
    guard let projectId = UlaqConfig.projectId() else { return nil }
    let clientId = UlaqConfig.resolveClientId()
    guard !clientId.isEmpty else { return nil }
    let fields = UlaqConfig.deviceFields()
    let locale = item.locale ?? Locale.current.identifier
    let canonical = [
      projectId,
      clientId,
      item.token ?? "",
      locale,
      fields.isEmulator ? "1" : "0",
      fields.debugMode ? "1" : "0",
      UlaqConfig.isTestDevice() ? "1" : "0",
      UlaqConfig.userId() ?? (UlaqConfig.isUserIdCleared() ? "__cleared__" : ""),
      fields.appVersionCode,
      UlaqConfig.sdkVersion,
      fields.osVersion,
      fields.appVersion,
      fields.brand,
      fields.model,
    ].joined(separator: "\u{1F}")
    return UlaqHmac.sha256Hex(canonical)
  }

  private static func submit(
    _ item: UlaqPending,
    completion: (() -> Void)? = nil,
    alreadyEnqueued: Bool = false
  ) {
    let shortTimeout = completion != nil
    if item.kind == .receipt && !alreadyEnqueued {
      UlaqConfig.enqueuePending(item)
    }
    let delay: TimeInterval
    if item.kind == .receipt && item.status == statusDelivered {
      if ProcessInfo.processInfo.isLowPowerModeEnabled {
        // Under Low Power Mode iOS aggressively caps NSE execution time.
        delay = 0
      } else {
        let maxJitter: TimeInterval = shortTimeout ? 2.0 : 5.0
        delay = Double.random(in: 0...maxJitter)
      }
    } else {
      delay = 0
    }
    let key = itemKey(item)
    queue.async {
      var helloHash: String?
      if item.kind == .hello {
        helloHash = helloFingerprint(item)
        if let hash = helloHash {
          if UlaqConfig.isHelloFresh(hash: hash) {
            UlaqLog.d("hello skip: unchanged within 24h")
            completion?()
            flush()
            return
          }
          if inFlightHelloHash == hash {
            UlaqLog.d("hello skip: identical hello already in-flight")
            completion?()
            return
          }
          inFlightHelloHash = hash
        }
        UlaqConfig.enqueuePending(item)
      }
      scheduledKeys.insert(key)
      let run = {
        scheduledKeys.remove(key)
        let ok = send(item, shortTimeout: shortTimeout)
        if let hash = helloHash, inFlightHelloHash == hash {
          inFlightHelloHash = nil
        }
        completion?()
        if ok {
          flush()
        }
      }
      if delay > 0 {
        queue.asyncAfter(deadline: .now() + delay, execute: run)
      } else {
        run()
      }
    }
  }

  private static func flush() {
    let items = UlaqConfig.drainPending()
    guard !items.isEmpty else { return }
    UlaqLog.d("flushing \(items.count) pending")

    for item in items where !scheduledKeys.contains(itemKey(item)) {
      if !send(item) {
        return
      }
    }
  }

  private static func send(_ item: UlaqPending, shortTimeout: Bool = false) -> Bool {
    if item.kind == .receipt,
       let nid = item.nid,
       UlaqConfig.isReceiptSent(nid: nid, status: item.status) {
      UlaqConfig.removePending(item)
      return true
    }
    var retryAfter: TimeInterval?
    do {
      try post(item, shortTimeout: shortTimeout)
      UlaqConfig.removePending(item)
      if item.kind == .hello, let hash = helloFingerprint(item) {
        UlaqConfig.recordHelloSent(hash: hash)
      } else if item.kind == .receipt, let nid = item.nid {
        UlaqConfig.markReceiptSent(nid: nid, status: item.status)
      }
      attempt = 0
      return true
    } catch let error as HttpFailure {
      UlaqLog.e("\(item.kind.rawValue) failed: HTTP \(error.code) \(error.body)")
      let retryable = error.code == 408 || error.code == 429 || error.code >= 500
      if !retryable {
        UlaqConfig.removePending(item)
        if item.kind == .receipt, let nid = item.nid {
          UlaqConfig.markReceiptSent(nid: nid, status: item.status)
        }
        return true
      }
      retryAfter = error.retryAfter
    } catch {
      UlaqLog.e("\(item.kind.rawValue) failed: \(error)")
    }

    UlaqConfig.enqueuePending(item)
    scheduleRetry(retryAfter: retryAfter)
    return false
  }

  private static func scheduleRetry(retryAfter: TimeInterval? = nil) {
    guard !retryScheduled else { return }
    retryScheduled = true
    let base: TimeInterval
    if let retryAfter {
      base = retryAfter
    } else {
      base = retryDelays[min(attempt, retryDelays.count - 1)]
      attempt += 1
    }
    let jitter = Double.random(in: 0...max(1.0, base * 0.25))
    let delay = base + jitter
    UlaqLog.d("retry in \(Int(delay))s")
    queue.asyncAfter(deadline: .now() + delay) {
      retryScheduled = false
      flush()
    }
  }

  private static func post(_ item: UlaqPending, shortTimeout: Bool = false) throws {
    guard let projectId = UlaqConfig.projectId(), let statsKey = UlaqConfig.statsKey() else {
      throw NSError(domain: "Ulaq", code: -1, userInfo: [NSLocalizedDescriptionKey: "config missing"])
    }

    let clientId = UlaqConfig.resolveClientId()
    guard !clientId.isEmpty else {
      throw NSError(domain: "Ulaq", code: -4, userInfo: [NSLocalizedDescriptionKey: "clientId unavailable"])
    }

    var body: [String: Any] = [
      "clientId": clientId,
      "platform": "ios",
    ]

    let path: String
    if item.kind == .hello {
      let fields = UlaqConfig.deviceFields()
      body["locale"] = item.locale ?? Locale.current.identifier
      body["isEmulator"] = fields.isEmulator
      body["debugMode"] = fields.debugMode
      body["isTestDevice"] = UlaqConfig.isTestDevice()
      if let currentUserId = UlaqConfig.userId() {
        body["userId"] = currentUserId
      } else if UlaqConfig.isUserIdCleared() {
        body["userId"] = ""
      }
      body["appVersionCode"] = fields.appVersionCode
      body["sdkVersion"] = UlaqConfig.sdkVersion
      body["osVersion"] = fields.osVersion
      body["appVersion"] = fields.appVersion
      body["brand"] = fields.brand
      body["model"] = fields.model
      if let registration = item.token {
        body[isFid(registration) ? "fid" : "token"] = registration
      }
      path = "/\(projectId)/hi"
    } else {
      body["status"] = item.status
      path = "/\(projectId)/n/\(item.nid ?? "")"
    }

    let rawData = try JSONSerialization.data(withJSONObject: body, options: [])
    guard let raw = String(data: rawData, encoding: .utf8) else {
      UlaqLog.w("POST \(path) skip: body encode failed")
      throw NSError(domain: "Ulaq", code: -2, userInfo: [NSLocalizedDescriptionKey: "body encode failed"])
    }

    let timestamp = Int64(Date().timeIntervalSince1970)
    let signature = UlaqHmac.signature(
      method: "POST",
      pathAndQuery: path,
      unixSeconds: timestamp,
      body: raw,
      key: statsKey
    )

    guard let url = URL(string: "\(UlaqConfig.baseUrl())/v1\(path)") else {
      UlaqLog.w("POST \(path) skip: bad url")
      throw NSError(domain: "Ulaq", code: -3, userInfo: [NSLocalizedDescriptionKey: "bad url"])
    }

    UlaqLog.d("POST start \(url) body=\(raw)")

    let timeout: TimeInterval = shortTimeout ? 4 : 15
    var request = URLRequest(url: url)
    request.httpMethod = "POST"
    request.timeoutInterval = timeout
    request.setValue("application/json", forHTTPHeaderField: "content-type")
    request.setValue("\(timestamp)", forHTTPHeaderField: "x-timestamp")
    request.setValue(signature, forHTTPHeaderField: "x-signature")
    request.httpBody = rawData

    let semaphore = DispatchSemaphore(value: 0)
    let box = ResponseBox()

    let task = URLSession.shared.dataTask(with: request) { data, response, error in
      var code = -1
      var retry: TimeInterval?
      var text = ""
      if let http = response as? HTTPURLResponse {
        code = http.statusCode
        retry = parseRetryAfter(http.value(forHTTPHeaderField: "retry-after"))
      }
      if let data, let decoded = String(data: data, encoding: .utf8) {
        text = decoded
      }
      box.store(error: error, statusCode: code, body: text, retryAfter: retry)
      semaphore.signal()
    }
    task.resume()

    if semaphore.wait(timeout: .now() + timeout) == .timedOut {
      task.cancel()
      throw URLError(.timedOut)
    }

    let snap = box.snapshot()
    if let requestError = snap.error {
      throw requestError
    }

    let statusCode = snap.statusCode
    let responseBody = snap.body
    let retryAfter = snap.retryAfter

    UlaqLog.d("POST response path=\(path) http=\(statusCode) body=\(responseBody)")
    if statusCode < 200 || statusCode > 299 {
      throw HttpFailure(code: statusCode, body: responseBody, retryAfter: retryAfter)
    }

    try checkLegacyEnvelopeError(responseBody)
  }

  private static func checkLegacyEnvelopeError(_ responseBody: String) throws {
    let text = responseBody.trimmingCharacters(in: .whitespacesAndNewlines)
    guard text.hasPrefix("{"),
          let data = text.data(using: .utf8),
          let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
          let status = json["status"] as? Bool,
          !status else {
      return
    }
    let message = (json["message"] as? String) ?? "Server rejected request"
    let lower = message.lowercased()
    let code: Int
    if lower.contains("too many") {
      code = 429
    } else if lower.contains("something went wrong") {
      code = 500
    } else {
      code = 400
    }
    throw HttpFailure(code: code, body: message, retryAfter: nil)
  }

  private static func parseRetryAfter(_ header: String?) -> TimeInterval? {
    guard let raw = trimmed(header), let seconds = Double(raw), seconds.isFinite else {
      return nil
    }
    return min(max(seconds, 1), 300)
  }
}
