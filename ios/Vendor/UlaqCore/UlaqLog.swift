import Foundation
import os

/// Shared logger for native Ulaq diagnostics.
///
/// Filter Console / device logs for subsystem `io.ulaq.sdk` or prefix `Ulaq`.
/// `d` / `w` respect `enabled`. `e` always logs.
public enum UlaqLog {
  private static let logger = Logger(subsystem: "io.ulaq.sdk", category: "Ulaq")

  /// Non-error diagnostics. Synced from defaults on init / NSE.
  public static var enabled: Bool = false

  public static func d(_ message: String) {
    guard enabled else { return }
    logger.debug("Ulaq \(message, privacy: .public)")
    print("Ulaq \(message)")
  }

  public static func w(_ message: String) {
    guard enabled else { return }
    logger.warning("Ulaq \(message, privacy: .public)")
    print("Ulaq WARN \(message)")
  }

  public static func e(_ message: String) {
    logger.error("Ulaq \(message, privacy: .public)")
    print("Ulaq ERR \(message)")
  }
}
