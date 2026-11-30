import SwiftUI

@main
struct LaneReportApp: App {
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
