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

    /// Wired by StatusBarController to mirror `iconStatus` onto the NSStatusItem.
    @ObservationIgnored var onStatusChange: ((RunStatus) -> Void)?

    /// `skipSideEffects` is for tests — no polling, no notification
    /// authorization request, no async provider re-enable.
    init(skipSideEffects: Bool = false) {
        config = ConfigStore.load()
        guard !skipSideEffects else { return }
        // Start immediately — MenuBarExtra label/content lifecycles are
        // unreliable for this (content is lazy, label tasks don't fire).
        NotificationService.requestAuthorization()
        startPolling()
        // Auto-enable providers that have a stored token — file reads
        // are cheap but keep it off init anyway (harmless async hop).
        Task.detached { [weak self] in
            let kinds = ConfigStore.secretsEnabledProviders()
            await MainActor.run {
                guard let self else { return }
                for kind in kinds {
                    switch kind {
                    case .github: self.config.github.enabled = true
                    case .forgejo: self.config.forgejo.enabled = true
                    case .cloudflare: self.config.cloudflare.enabled = true
                    }
                }
            }
        }
    }

    /// Worst status across all reports.
    var overall: RunStatus {
        reports.map(\.effectiveStatus).max(by: { $0.severity < $1.severity }) ?? .neutral
    }

    /// What the menu-bar lamp shows, per `config.iconStatusMode` —
    /// `.latest` picks the most recently updated run's status so a
    /// stale red lane stops pinning the lamp once something greener
    /// builds; `.worst` keeps the classic any-lane-red = lamp-red.
    /// Lanes without a dated run (fetch errors) sort last but still
    /// report `.failure` when nothing has a timestamp at all.
    /// Active runs rank as live events: a queued run's updatedAt stays
    /// frozen at enqueue time for the whole wait, so a finished lane
    /// that merely happened to update more recently must not mask it.
    var iconStatus: RunStatus {
        switch config.iconStatusMode {
        case .worst:
            return overall
        case .latest:
            return reports
                .max(by: {
                    ($0.effectiveStatus.isActive ? 1 : 0, $0.run?.updatedAt ?? .distantPast)
                        < ($1.effectiveStatus.isActive ? 1 : 0, $1.run?.updatedAt ?? .distantPast)
                })
                .map(\.effectiveStatus) ?? .neutral
        }
    }

    /// Re-push the lamp without a poll — settings toggles apply instantly.
    func updateStatusIcon() {
        onStatusChange?(iconStatus)
    }

    /// Failures first, then alphabetical — the board's row order.
    static func sortReports(_ reports: [ItemReport]) -> [ItemReport] {
        reports.sorted {
            if $0.effectiveStatus.severity != $1.effectiveStatus.severity {
                return $0.effectiveStatus.severity > $1.effectiveStatus.severity
            }
            return $0.item.displayName < $1.item.displayName
        }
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

        let providers = await makeProviders()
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
        reports = Self.sortReports(results)
        providerErrors = errors
        lastRefresh = Date()
        let dump = results.map { "\($0.id)=\($0.effectiveStatus.rawValue)" }.joined(separator: " ")
        log.notice("refresh: \(dump, privacy: .public)")
        onStatusChange?(iconStatus)
        for (kind, error) in errors {
            log.warning("\(kind.rawValue): \(error)")
        }
        for report in results where report.error != nil {
            log.warning("\(report.id): \(report.error!)")
        }
    }

    // MARK: - Providers & credentials

    /// Resolves and caches provider credentials. Credential subprocesses
    /// (`gh`, `git credential`) can block, so never call on the main actor.
    final class TokenResolver: @unchecked Sendable {
        private var cache: [SecretsStore.Account: String] = [:]
        private let lock = NSLock()

        func token(_ account: SecretsStore.Account,
                   source: @Sendable () -> String?) -> String? {
            lock.lock()
            if let c = cache[account] { lock.unlock(); return c }
            lock.unlock()
            if let saved = SecretsStore.read(account), !saved.isEmpty {
                lock.lock(); cache[account] = saved; lock.unlock()
                return saved
            }
            guard let found = source(), !found.isEmpty else { return nil }
            SecretsStore.save(account, found)
            lock.lock(); cache[account] = found; lock.unlock()
            return found
        }

        func save(_ account: SecretsStore.Account, _ value: String) {
            lock.lock()
            cache[account] = value.isEmpty ? nil : value
            lock.unlock()
            if value.isEmpty { SecretsStore.delete(account) }
            else { SecretsStore.save(account, value) }
        }

        func has(_ account: SecretsStore.Account) -> Bool {
            lock.lock(); defer { lock.unlock() }
            if let c = cache[account] { return !c.isEmpty }
            if let t = SecretsStore.read(account) { return !t.isEmpty }
            return false
        }
    }

    let tokens = TokenResolver()

    func makeProviders() async -> [any StatusProvider] {
        let cfg = config
        let resolver = tokens
        return await Task.detached {
            var out: [any StatusProvider] = []
            if cfg.github.enabled,
               let t = resolver.token(.github, source: { CredentialSources.gitHubToken() }) {
                out.append(GitHubProvider(token: t))
            }
            if cfg.forgejo.enabled,
               let t = resolver.token(.forgejo, source: {
                   let host = URL(string: cfg.forgejo.baseURL)?.host() ?? cfg.forgejo.baseURL
                   return CredentialSources.forgejoToken(host: host)
               }) {
                out.append(ForgejoProvider(base: cfg.forgejo.baseURL, token: t))
            }
            if cfg.cloudflare.enabled, !cfg.cloudflare.accountID.isEmpty,
               let t = SecretsStore.read(.cloudflare), !t.isEmpty {
                out.append(CloudflareProvider(accountID: cfg.cloudflare.accountID, token: t))
            }
            return out
        }.value
    }

    var forgejoHost: String {
        URL(string: config.forgejo.baseURL)?.host() ?? config.forgejo.baseURL
    }

    func saveToken(_ account: SecretsStore.Account, _ value: String) {
        tokens.save(account, value)
    }

    func hasToken(_ account: SecretsStore.Account) -> Bool {
        tokens.has(account)
    }

    /// Jobs/stages for the run shown by `report` — empty when the provider
    /// has no jobs API or the report carries no run id.
    func jobs(for report: ItemReport) async throws -> [JobInfo] {
        guard let runID = report.run?.runID else { return [] }
        for provider in await makeProviders() where provider.kind == report.item.provider {
            return try await provider.jobs(for: report.item, runID: runID)
        }
        return []
    }

    func discover(_ kind: ProviderKind) async throws -> [DiscoverableItem] {
        let cfg = config
        let resolver = tokens
        let provider: any StatusProvider = try await Task.detached {
            switch kind {
            case .github:
                guard let t = resolver.token(.github, source: { CredentialSources.gitHubToken() }) else {
                    throw APIError.notAuthenticated
                }
                return GitHubProvider(token: t)
            case .forgejo:
                guard let t = resolver.token(.forgejo, source: {
                    let host = URL(string: cfg.forgejo.baseURL)?.host() ?? cfg.forgejo.baseURL
                    return CredentialSources.forgejoToken(host: host)
                }) else {
                    throw APIError.notAuthenticated
                }
                return ForgejoProvider(base: cfg.forgejo.baseURL, token: t)
            case .cloudflare:
                guard let t = SecretsStore.read(.cloudflare),
                      !cfg.cloudflare.accountID.isEmpty else {
                    throw APIError.notAuthenticated
                }
                return CloudflareProvider(accountID: cfg.cloudflare.accountID, token: t)
            }
        }.value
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
