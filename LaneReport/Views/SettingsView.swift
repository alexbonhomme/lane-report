import SwiftUI

struct SettingsView: View {
    @Environment(AppState.self) private var appState
    /// Mirrors the LaunchAgent plist on disk — the plist's existence is
    /// the state, so it's re-read on appear and after each apply.
    @State private var launchAtLogin = LaunchAgent.isInstalled

    var body: some View {
        @Bindable var state = appState

        return Form {
            Section("GitHub Actions") {
                ProviderAuthSection(
                    kind: .github, account: .github,
                    importHint: "Auto-detected from `gh` CLI when enabled")
            }
            Section("Forgejo Actions") {
                LabeledContent("Base URL") {
                    TextField("https://git.example.com", text: $state.config.forgejo.baseURL)
                        .textFieldStyle(.roundedBorder)
                        .frame(width: 220)
                }
                ProviderAuthSection(
                    kind: .forgejo, account: .forgejo,
                    importHint: "Auto-detected from git credentials when enabled")
            }
            Section("Cloudflare Workers") {
                LabeledContent("Account ID") {
                    TextField("32-char account id", text: $state.config.cloudflare.accountID)
                        .textFieldStyle(.roundedBorder)
                        .frame(width: 220)
                }
                ProviderAuthSection(
                    kind: .cloudflare, account: .cloudflare,
                    importHint: "User-owned API token (My Profile → API Tokens)")
            }
            Section("General") {
                LabeledContent("Poll interval") {
                    Picker("", selection: $state.config.pollInterval) {
                        Text("30 s").tag(TimeInterval(30))
                        Text("1 min").tag(TimeInterval(60))
                        Text("2 min").tag(TimeInterval(120))
                        Text("5 min").tag(TimeInterval(300))
                        Text("10 min").tag(TimeInterval(600))
                    }
                    .labelsHidden()
                    .frame(width: 110)
                    .onChange(of: appState.config.pollInterval) {
                        appState.restartPolling()
                    }
                }
                LabeledContent("Menu-bar icon") {
                    Picker("", selection: $state.config.iconStatusMode) {
                        Text("Latest build").tag(IconStatusMode.latest)
                        Text("Worst status").tag(IconStatusMode.worst)
                    }
                    .labelsHidden()
                    .frame(width: 130)
                    .onChange(of: appState.config.iconStatusMode) {
                        appState.updateStatusIcon()
                    }
                }
                Toggle("Failure notifications", isOn: $state.config.notificationsEnabled)
                Toggle("Open at login", isOn: $launchAtLogin)
                    .onAppear { launchAtLogin = LaunchAgent.isInstalled }
                    .onChange(of: launchAtLogin) {
                        LaunchAgent.setInstalled(launchAtLogin)
                        // Self-correct if the write failed.
                        launchAtLogin = LaunchAgent.isInstalled
                    }
            }
            if !appState.config.watched.isEmpty {
                Section("Watched (\(appState.config.watched.count))") {
                    ForEach(appState.config.watched, id: \.key) { item in
                        LabeledContent {
                            Button(role: .destructive) {
                                appState.config.watched.removeAll { $0.key == item.key }
                            } label: {
                                Image(systemName: "minus.circle")
                            }
                            .buttonStyle(.borderless)
                        } label: {
                            Text("\(item.provider.rawValue): \(item.displayName)")
                                .lineLimit(1)
                        }
                    }
                }
            }
        }
        .formStyle(.grouped)
        .frame(width: 480, height: 560)
    }
}

/// Enable toggle + token field + discovery checklist for one provider.
struct ProviderAuthSection: View {
    let kind: ProviderKind
    let account: SecretsStore.Account
    let importHint: String

    @Environment(AppState.self) private var appState
    @State private var tokenInput = ""
    @State private var discovered: [DiscoverableItem] = []
    @State private var discovering = false
    @State private var discoverError: String?

    var body: some View {
        Toggle("Enabled", isOn: enabledBinding)

        HStack {
            SecureField(tokenPlaceholder, text: $tokenInput)
                .textFieldStyle(.roundedBorder)
                .onSubmit { saveToken() }
            Button(appState.hasToken(account) ? "Replace" : "Save") { saveToken() }
                .disabled(tokenInput.isEmpty)
            if appState.hasToken(account) {
                Button("Clear") {
                    appState.saveToken(account, "")
                    tokenInput = ""
                }
            }
        }
        if appState.hasToken(account) {
            Label("Token stored (0600 secrets.json)", systemImage: "key.fill")
                .font(.caption).foregroundStyle(.secondary)
        } else {
            Text(importHint).font(.caption).foregroundStyle(.secondary)
        }

        discoveryRows
    }

    @ViewBuilder private var discoveryRows: some View {
        if providerEnabled {
            HStack {
                Button(discovered.isEmpty ? "Find watchable items" : "Refresh list") {
                    Task { await runDiscovery() }
                }
                .disabled(discovering)
                if discovering { ProgressView().controlSize(.small) }
                if let discoverError {
                    Text(discoverError).font(.caption).foregroundStyle(.red).lineLimit(1)
                }
            }
            ForEach(discovered, id: \.watchedItem.key) { item in
                Toggle(item.displayName, isOn: Binding(
                    get: { appState.isWatched(item) },
                    set: { appState.toggleWatched(item, watched: $0) }))
            }
        }
    }

    private var providerEnabled: Bool {
        switch kind {
        case .github: appState.config.github.enabled
        case .forgejo: appState.config.forgejo.enabled
        case .cloudflare: appState.config.cloudflare.enabled
        }
    }

    private var enabledBinding: Binding<Bool> {
        Binding(
            get: { providerEnabled },
            set: { on in
                switch kind {
                case .github: appState.config.github.enabled = on
                case .forgejo: appState.config.forgejo.enabled = on
                case .cloudflare: appState.config.cloudflare.enabled = on
                }
            })
    }

    private var tokenPlaceholder: String {
        appState.hasToken(account) ? "Stored — paste new to replace" : "API token"
    }

    private func saveToken() {
        appState.saveToken(account, tokenInput)
        tokenInput = ""
    }

    private func runDiscovery() async {
        discovering = true
        discoverError = nil
        defer { discovering = false }
        do {
            discovered = try await appState.discover(kind)
        } catch {
            discoverError = error.localizedDescription
        }
    }
}
