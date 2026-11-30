import Foundation
import UserNotifications
import os

/// Fires a native notification when an item transitions into failure.
/// Falls back to AppleScript `display notification` when
/// UNUserNotificationCenter can't authorize (ad-hoc signed builds).
@MainActor
enum NotificationService {
    private static let log = Logger(subsystem: "com.alexbonhomme.lane-report",
                                    category: "notify")
    /// Set by `requestAuthorization` completion — nil until it resolves, so
    /// an early failure still lands somewhere via the fallback.
    private static var authorized: Bool?

    static func requestAuthorization() {
        // UNUserNotificationCenter throws when there's no app bundle
        // (bare-binary launches used to dodge menu-bar gating on Tahoe).
        guard Bundle.main.bundleIdentifier != nil else {
            authorized = false
            return
        }
        UNUserNotificationCenter.current()
            .requestAuthorization(options: [.alert, .sound]) { granted, error in
                Task { @MainActor in
                    authorized = granted && error == nil
                    if let error {
                        log.warning("notification authorization failed: \(error.localizedDescription) — using AppleScript fallback")
                    } else if !granted {
                        log.warning("notification authorization denied — using AppleScript fallback")
                    }
                }
            }
    }

    /// `previous`/`current` keyed by item key ("provider:id").
    static func notifyFailures(
        previous: [String: RunStatus],
        current: [ItemReport]
    ) {
        for report in current {
            guard report.effectiveStatus == .failure,
                  previous[report.id] != .failure else { continue }
            post(title: "\(report.item.displayName) failed", body: body(for: report))
        }
    }

    private static func body(for report: ItemReport) -> String {
        if let error = report.error { return error }
        var parts: [String] = []
        if let w = report.run?.workflow { parts.append(w) }
        if let b = report.run?.branch { parts.append(b) }
        return parts.isEmpty ? report.item.provider.displayName : parts.joined(separator: " · ")
    }

    private static func post(title: String, body: String) {
        if authorized == true {
            let content = UNMutableNotificationContent()
            content.title = title
            content.body = body
            content.sound = .default
            let request = UNNotificationRequest(
                identifier: UUID().uuidString, content: content, trigger: nil)
            UNUserNotificationCenter.current().add(request)
        } else {
            let src = "display notification \(body.appleScriptQuoted) with title \(title.appleScriptQuoted) sound name \"Glass\""
            if let script = NSAppleScript(source: src) {
                var err: NSDictionary?
                script.executeAndReturnError(&err)
                if let err { log.error("applescript notification failed: \(err)") }
            }
        }
    }
}

private extension String {
    /// `"..."` AppleScript string literal with escapes.
    var appleScriptQuoted: String {
        let escaped = self
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
            .replacingOccurrences(of: "\n", with: " ")
        return "\"\(escaped)\""
    }
}
