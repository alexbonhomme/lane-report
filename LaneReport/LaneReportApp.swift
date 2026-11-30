import SwiftUI
import os

private let log = Logger(subsystem: "com.alexbonhomme.lane-report", category: "app")

/// macOS 26 hides menu-bar items it considers crowded/unwanted and can ask
/// the app to terminate when the item disappears. Keep running unless the
/// user actually hit Quit — polling + notifications are the app's whole
/// job, visible item or not.
@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    /// Set by the footer Quit button before calling terminate.
    /// Static — `NSApp.delegate as? AppDelegate` casts are unreliable
    /// from popover-hosted SwiftUI content.
    nonisolated(unsafe) static var userInitiatedQuit = false

    /// Owns the NSStatusItem + popover (manual — MenuBarExtra was unreliable
    /// on macOS 26: blank item, self-termination).
    private(set) var statusBar: StatusBarController?

    /// Called from LaneReportApp.init (nonisolated) once AppState exists.
    nonisolated func installStatusBar(appState: AppState) {
        Task { @MainActor in
            guard statusBar == nil else { return }
            statusBar = StatusBarController(appState: appState)
        }
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        if Self.userInitiatedQuit {
            statusBar?.shutdown()
            return .terminateNow
        }
        log.warning("system terminate request cancelled — menu bar item likely hidden by macOS")
        return .terminateCancel
    }
}

@main
struct LaneReportApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @State private var appState = AppState()

    init() {
        appDelegate.installStatusBar(appState: appState)
    }

    var body: some Scene {
        Settings {
            SettingsView()
                .environment(appState)
        }
    }
}
