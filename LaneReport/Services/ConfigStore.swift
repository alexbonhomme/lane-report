import Foundation

/// Persists `AppConfig` to Application Support.
enum ConfigStore {
    /// Assignable so tests can redirect to a temp file.
    nonisolated(unsafe) static var fileURL: URL = {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory,
                                           in: .userDomainMask)[0]
            .appendingPathComponent("LaneReport", isDirectory: true)
        return dir.appendingPathComponent("config.json")
    }()

    static func load() -> AppConfig {
        guard let data = try? Data(contentsOf: fileURL),
              let config = try? JSONDecoder().decode(AppConfig.self, from: data) else {
            return AppConfig()
        }
        return config
    }

    /// Providers that have a stored token — used to auto-enable them.
    static func secretsEnabledProviders() -> Set<ProviderKind> {
        var kinds: Set<ProviderKind> = []
        if SecretsStore.read(.github) != nil { kinds.insert(.github) }
        if SecretsStore.read(.forgejo) != nil { kinds.insert(.forgejo) }
        if SecretsStore.read(.cloudflare) != nil { kinds.insert(.cloudflare) }
        return kinds
    }

    static func save(_ config: AppConfig) {
        let url = fileURL
        try? FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try? encoder.encode(config).write(to: url, options: .atomic)
    }
}
