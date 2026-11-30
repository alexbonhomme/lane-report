import SwiftUI
import os

private let log = Logger(subsystem: "com.alexbonhomme.lane-report", category: "app")

/// macOS 26 hides menu-bar items it considers crowded/unwanted and then
/// the MenuBarExtra scene lets the app terminate itself. Keep running
/// unless the user actually hit Quit — polling + notifications are the
/// app's whole job, visible item or not.
final class AppDelegate: NSObject, NSApplicationDelegate {
    /// Set by the footer Quit button before calling terminate.
    var userInitiatedQuit = false

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        if userInitiatedQuit { return .terminateNow }
        log.warning("system terminate request cancelled — menu bar item likely hidden by macOS (re-enable in System Settings → Control Center → Menu Bar)")
        return .terminateCancel
    }
}

@main
struct LaneReportApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @State private var appState = AppState()

    var body: some Scene {
        MenuBarExtra {
            BoardView()
                .environment(appState)
        } label: {
            MenuBarIcon(status: appState.overall)
        }
        .menuBarExtraStyle(.window)

        Settings {
            SettingsView()
                .environment(appState)
        }
    }
}

struct MenuBarIcon: View {
    let status: RunStatus

    var body: some View {
        Image(systemName: symbol)
            .symbolRenderingMode(.palette)
            .foregroundStyle(.white, color)
    }

    private var symbol: String {
        switch status {
        case .success: "checkmark.circle.fill"
        case .failure: "xmark.octagon.fill"
        case .running, .queued: "arrow.triangle.2.circlepath.circle.fill"
        case .cancelled: "slash.circle.fill"
        case .neutral: "minus.circle.fill"
        }
    }

    private var color: Color {
        switch status {
        case .success: .green
        case .failure: .red
        case .running, .queued: .orange
        case .cancelled, .neutral: .gray
        }
    }
}
