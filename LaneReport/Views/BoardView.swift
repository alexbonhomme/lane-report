import Foundation
import SwiftUI

struct BoardView: View {
    @Environment(AppState.self) private var appState

    /// Wired by StatusBarController — opens the app's own settings
    /// window. The Settings-scene responder trick (`showSettingsWindow:`)
    /// is unreliable on macOS 26 from hosted popover content.
    var onOpenSettings: (() -> Void)?

    private func openSettings() {
        onOpenSettings?()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
            Divider()
            content
            Divider()
            footer
        }
        .frame(width: 400)
    }

    private var header: some View {
        HStack {
            Text("Lane Report")
                .font(.title3.weight(.semibold))
            Spacer()
            if let last = appState.lastRefresh {
                Text(last, style: .time)
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
            Button {
                Task { await appState.refresh() }
            } label: {
                Image(systemName: appState.isRefreshing
                      ? "arrow.triangle.2.circlepath" : "arrow.clockwise")
                    .font(.body)
            }
            .buttonStyle(.borderless)
            .disabled(appState.isRefreshing)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
    }

    @ViewBuilder private var content: some View {
        if !appState.hasProviders {
            emptyState("No providers configured.",
                       hint: "Open Settings to connect GitHub, Forgejo or Cloudflare.")
        } else if appState.config.watched.isEmpty {
            emptyState("Nothing watched yet.",
                       hint: "Open Settings and tick repos or workers to monitor.")
        } else if appState.reports.isEmpty {
            VStack(spacing: 8) {
                ProgressView()
                Text("Fetching status…").font(.callout).foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 32)
        } else {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0, pinnedViews: .sectionHeaders) {
                    ForEach(ProviderKind.allCases, id: \.self) { kind in
                        let section = appState.reports.filter { $0.item.provider == kind }
                        if !section.isEmpty {
                            ProviderSection(kind: kind,
                                            reports: section,
                                            error: appState.providerErrors[kind])
                        }
                    }
                }
            }
            .frame(maxHeight: 640)
        }
    }

    private func emptyState(_ title: String, hint: String) -> some View {
        VStack(spacing: 8) {
            Text(title).font(.body)
            Text(hint).font(.callout).foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
            Button("Open Settings") { openSettings() }
                .padding(.top, 4)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 32)
        .padding(.horizontal, 24)
    }

    private var footer: some View {
        HStack {
            Button {
                openSettings()
            } label: {
                Image(systemName: "gearshape")
                    .font(.system(size: 15))
            }
            .buttonStyle(.borderless)
            .keyboardShortcut(",", modifiers: .command)

            Spacer()

            Button("Quit") {
                AppDelegate.userInitiatedQuit = true
                NSApp.terminate(nil)
                // Fallback if termination is vetoed anyway — tell the
                // helper to die, then force it.
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
                    DistributedNotificationCenter.default().postNotificationName(
                        Notification.Name("com.alexbonhomme.lane-report.helper.quit"),
                        object: nil, deliverImmediately: true)
                    exit(0)
                }
            }
            .buttonStyle(.borderless)
            .foregroundStyle(.secondary)
            .font(.callout)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 9)
    }
}
