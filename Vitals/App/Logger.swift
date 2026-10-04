import Foundation
import OSLog

enum AppLogger {
    static let sampler = Logger(subsystem: "com.vitals", category: "Sampler")
    static let ui = Logger(subsystem: "com.vitals", category: "UI")
    static let settings = Logger(subsystem: "com.vitals", category: "Settings")
    static let codex = Logger(subsystem: "com.vitals", category: "Codex")
}
