import Foundation
import os

/// Mojave port: upstream used os.Logger (macOS 11+). This is the same
/// shape — one logger per subsystem area — backed by os_log
/// (macOS 10.12+) instead. Call sites pass plain interpolated strings;
/// the privacy: annotations upstream used have no equivalent here and
/// were dropped (nothing sensitive is logged by design).
struct SimpleLogger {
    private let log: OSLog

    init(subsystem: String, category: String) {
        log = OSLog(subsystem: subsystem, category: category)
    }

    func info(_ message: String) { os_log("%{public}@", log: log, type: .info, message as NSString) }
    func warning(_ message: String) { os_log("%{public}@", log: log, type: .default, message as NSString) }
    func error(_ message: String) { os_log("%{public}@", log: log, type: .error, message as NSString) }
}

enum Log {
    static let app = SimpleLogger(subsystem: Config.bundleID, category: "app")
    static let display = SimpleLogger(subsystem: Config.bundleID, category: "display")
}
