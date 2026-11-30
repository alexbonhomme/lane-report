import Foundation
import os

private let log = Logger(subsystem: "com.alexbonhomme.lane-report", category: "launchagent")

/// Per-user LaunchAgent that opens Lane Report at login.
///
/// `open -b` resolves the bundle id through LaunchServices when the
/// agent fires, so the job keeps working when the .app moves or gets
/// rebuilt somewhere else (DerivedData churn) — a hardcoded executable
/// path would rot silently.
enum LaunchAgent {
    static let label = "com.alexbonhomme.lane-report"

    /// Assignable so tests can redirect to a temp file.
    nonisolated(unsafe) static var plistURL: URL =
        FileManager.default.homeDirectoryForCurrentUser
            .appending(path: "Library/LaunchAgents/\(label).plist")

    /// Plist present == enabled. That's the whole mechanism: the agent
    /// only acts at load time (RunAtLoad), so a loaded-but-since-removed
    /// job can't fire again this session — no bootout needed.
    static var isInstalled: Bool {
        FileManager.default.fileExists(atPath: plistURL.path)
    }

    static func setInstalled(_ on: Bool) {
        do {
            if on {
                let plist = AgentPlist(
                    label: label,
                    programArguments: ["/usr/bin/open", "-g", "-b",
                                       Bundle.main.bundleIdentifier ?? label],
                    runAtLoad: true)
                let data = try PropertyListEncoder().encode(plist)
                try FileManager.default.createDirectory(
                    at: plistURL.deletingLastPathComponent(), withIntermediateDirectories: true)
                try data.write(to: plistURL, options: .atomic)
                log.notice("launch agent installed at \(plistURL.path, privacy: .public)")
            } else if isInstalled {
                try FileManager.default.removeItem(at: plistURL)
                log.notice("launch agent removed")
            }
        } catch {
            log.error("launch agent update failed: \(error.localizedDescription, privacy: .public)")
        }
    }
}

/// Serialized as `~/Library/LaunchAgents/<Label>.plist`. Explicit mapping
/// keys keep the Swift fields lowerCamelCase.
private struct AgentPlist: Codable {
    var label: String
    var programArguments: [String]
    var runAtLoad: Bool

    enum CodingKeys: String, CodingKey {
        case label = "Label"
        case programArguments = "ProgramArguments"
        case runAtLoad = "RunAtLoad"
    }
}
