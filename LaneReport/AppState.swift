import Foundation
import os

private let log = Logger(subsystem: "com.alexbonhomme.lane-report", category: "app")

@MainActor @Observable
final class AppState {
    var config: AppConfig {
        didSet { ConfigStore.save(config) }
    }
    var reports: [ItemReport] = []
    var providerErrors: [ProviderKind: String] = [:]
    var isRefreshing = false
    var lastRefresh: Date?

    private var lastStatuses: [String: RunStatus] = [:]
    private var pollTask: Task<Void, Never>?

    /// Wired by StatusBarController to mirror `overall` onto the NSStatusItem.
    @ObservationIgnored var onStatusChange: ((RunStatus) -> Void)?

    init() {
        config = ConfigStore.load()
        // Start immediately — MenuBarExtra label/content lifecycles are
        // unreliable for this (content is lazy, label tasks don't fire).
        NotificationService.requestAuthorization()
        startPolling()
    }

    /// Worst status across all reports — drives the menu-bar icon.
    var overall: RunStatus {
        reports.map(\.effectiveStatus).max(by: { $0.severity < $1.severity }) ?? .neutral
    }

    var hasProviders: Bool {
        config.github.enabled || config.forgejo.enabled || config.cloudflare.enabled
    }

    func startPolling() {
        pollTask?.cancel()
        pollTask = Task { [weak self] in
            while !Task.isCancelled {
                await self?.refresh()
                let interval = self?.config.pollInterval ?? 60
                try? await Task.sleep(for: .seconds(max(10, interval)))
            }
        }
    }

    func stopPolling() {
        pollTask?.cancel()
        pollTask = nil
    }

    func restartPolling() {
        startPolling()
    }

    func refresh() async {
        guard !isRefreshing else { return }
        isRefreshing = true
        defer { isRefreshing = false }

        let providers = makeProviders()
        let watched = config.watched
        var results: [ItemReport] = []
        var errors: [ProviderKind: String] = [:]

        await withTaskGroup(of: (ProviderKind, Result<[ItemReport], Error>).self) { group in
            for provider in providers {
                let items = watched.filter { $0.provider == provider.kind }
                guard !items.isEmpty else { continue }
                group.addTask {
                    do {
                        return (provider.kind, .success(try await provider.reports(for: items)))
                    } catch {
                        return (provider.kind, .failure(error))
                    }
                }
            }
            for await (kind, result) in group {
                switch result {
                case .success(let r): results += r
                case .failure(let e): errors[kind] = e.localizedDescription
                }
            }
        }

        if config.notificationsEnabled {
            NotificationService.notifyFailures(previous: lastStatuses, current: results)
        }
        lastStatuses = Dictionary(uniqueKeysWithValues:
            results.map { ($0.id, $0.effectiveStatus) })
        reports = results.sorted {
            if $0.effectiveStatus.severity != $1.effectiveStatus.severity {
                return $0.effectiveStatus.severity > $1.effectiveStatus.severity
            }
            return $0.item.displayName < $1.item.displayName
        }
        providerErrors = errors
        lastRefresh = Date()
        let dump = results.map { "\($0.id)=\($0.effectiveStatus.rawValue)" }.joined(separator: " ")
        log.notice("refresh: \(dump, privacy: .public)")
        onStatusChange?(overall)
        for (kind, error) in errors {
            log.warning("\(kind.rawValue): \(error)")
        }
        for report in results where report.error != nil {
            log.warning("\(report.id): \(report.error!)")
        }
    }

    // MARK: - Providers & credentials

    func makeProviders() -> [any StatusProvider] {
        var out: [any StatusProvider] = []
        if config.github.enabled, let t = githubToken() {
            out.append(GitHubProvider(token: t))
        }
        if config.forgejo.enabled, let t = forgejoToken() {
            out.append(ForgejoProvider(base: config.forgejo.baseURL, token: t))
        }
        if config.cloudflare.enabled, !config.cloudflare.accountID.isEmpty,
           let t = KeychainStore.read(.cloudflare), !t.isEmpty {
            out.append(CloudflareProvider(accountID: config.cloudflare.accountID, token: t))
        }
        return out
    }

    /// Token for `account`: Keychain first, then `source` (which caches
    /// the result into the Keychain on success).
    private func token(_ account: KeychainStore.Account,
                       source: () -> String?) -> String? {
        if let saved = KeychainStore.read(account), !saved.isEmpty { return saved }
        guard let found = source(), !found.isEmpty else { return nil }
        KeychainStore.save(account, found)
        return found
    }

    func githubToken() -> String? {
        token(.github) { CredentialSources.gitHubToken() }
    }

    func forgejoToken() -> String? {
        token(.forgejo) { CredentialSources.forgejoToken(host: forgejoHost) }
    }

    var forgejoHost: String {
        URL(string: config.forgejo.baseURL)?.host() ?? config.forgejo.baseURL
    }

    func saveToken(_ account: KeychainStore.Account, _ value: String) {
        if value.isEmpty {
            KeychainStore.delete(account)
        } else {
            KeychainStore.save(account, value)
        }
    }

    func hasToken(_ account: KeychainStore.Account) -> Bool {
        if let t = KeychainStore.read(account) { return !t.isEmpty }
        return false
    }

    /// Jobs/stages for the run shown by `report` — empty when the provider
    /// has no jobs API or the report carries no run id.
    func jobs(for report: ItemReport) async throws -> [JobInfo] {
        guard let runID = report.run?.runID else { return [] }
        for provider in makeProviders() where provider.kind == report.item.provider {
            return try await provider.jobs(for: report.item, runID: runID)
        }
        return []
    }

    func discover(_ kind: ProviderKind) async throws -> [DiscoverableItem] {
        let provider: any StatusProvider
        switch kind {
        case .github:
            guard let t = githubToken() else { throw APIError.notAuthenticated }
            provider = GitHubProvider(token: t)
        case .forgejo:
            guard let t = forgejoToken() else { throw APIError.notAuthenticated }
            provider = ForgejoProvider(base: config.forgejo.baseURL, token: t)
        case .cloudflare:
            guard let t = KeychainStore.read(.cloudflare),
                  !config.cloudflare.accountID.isEmpty else {
                throw APIError.notAuthenticated
            }
            provider = CloudflareProvider(accountID: config.cloudflare.accountID, token: t)
        }
        return try await provider.discover()
    }

    func toggleWatched(_ item: DiscoverableItem, watched: Bool) {
        if watched {
            if !config.watched.contains(where: { $0.key == item.watchedItem.key }) {
                config.watched.append(item.watchedItem)
            }
        } else {
            config.watched.removeAll { $0.key == item.watchedItem.key }
        }
    }

    func isWatched(_ item: DiscoverableItem) -> Bool {
        config.watched.contains { $0.key == item.watchedItem.key }
    }
}
