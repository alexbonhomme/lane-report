import Foundation

/// Persists `AppConfig` to Application Support.
enum ConfigStore {
    static var fileURL: URL {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory,
                                           in: .userDomainMask)[0]
            .appendingPathComponent("LaneReport", isDirectory: true)
        return dir.appendingPathComponent("config.json")
    }

    static func load() -> AppConfig {
        guard let data = try? Data(contentsOf: fileURL),
              var config = try? JSONDecoder().decode(AppConfig.self, from: data) else {
            return AppConfig()
        }
        // Migrate: mark providers enabled if a token already exists in keychain.
        if KeychainStore.read(.github) != nil { config.github.enabled = true }
        if KeychainStore.read(.forgejo) != nil { config.forgejo.enabled = true }
        if KeychainStore.read(.cloudflare) != nil { config.cloudflare.enabled = true }
        return config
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
