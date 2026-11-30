import SwiftUI

struct BoardView: View {
    @Environment(AppState.self) private var appState

    /// Works from both the popover (NSHostingController) and normal scenes:
    /// the Settings scene registers `showSettingsWindow:` on the responder chain.
    private func openSettings() {
        NSApp.activate(ignoringOtherApps: true)
        NSApp.sendAction(Selector(("showSettingsWindow:")), to: nil, from: nil)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
            Divider()
            content
            Divider()
            footer
        }
        .frame(width: 380)
    }

    private var header: some View {
        HStack {
            Text("Lane Report")
                .font(.headline)
            Spacer()
            if let last = appState.lastRefresh {
                Text(last, style: .time)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Button {
                Task { await appState.refresh() }
            } label: {
                Image(systemName: appState.isRefreshing
                      ? "arrow.triangle.2.circlepath" : "arrow.clockwise")
            }
            .buttonStyle(.borderless)
            .disabled(appState.isRefreshing)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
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
                Text("Fetching status…").font(.caption).foregroundStyle(.secondary)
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
            .frame(maxHeight: 420)
        }
    }

    private func emptyState(_ title: String, hint: String) -> some View {
        VStack(spacing: 6) {
            Text(title).font(.callout)
            Text(hint).font(.caption).foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
            Button("Open Settings") { openSettings() }
                .controlSize(.small)
                .padding(.top, 4)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 28)
        .padding(.horizontal, 20)
    }

    private var footer: some View {
        HStack {
            Button {
                openSettings()
            } label: {
                Image(systemName: "gearshape")
            }
            .buttonStyle(.borderless)
            .keyboardShortcut(",", modifiers: .command)

            Spacer()

            Button("Quit") {
                (NSApp.delegate as? AppDelegate)?.userInitiatedQuit = true
                NSApplication.shared.terminate(nil)
            }
            .buttonStyle(.borderless)
            .foregroundStyle(.secondary)
            .font(.caption)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
    }
}
