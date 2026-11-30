import Foundation

/// Token storage as a `0600` JSON file — deliberately NOT the Keychain.
///
/// Keychain ACL grants bind to the app's code signature, which changes on
/// every ad-hoc rebuild: macOS then re-prompts once per stored item at
/// launch. A plain file avoids the prompts entirely while staying
/// owner-readable only (same threat model as `.env` files).
enum SecretsStore {
    /// Assignable so tests can redirect to a temp file.
    nonisolated(unsafe) static var fileURL: URL = {
        FileManager.default
            .homeDirectoryForCurrentUser
            .appending(path: "Library/Application Support/LaneReport/secrets.json")
    }()

    enum Account: String, CaseIterable {
        case github, forgejo, cloudflare
    }

    static func read(_ account: Account) -> String? {
        load()[account.rawValue]
    }

    static func save(_ account: Account, _ value: String) {
        var all = load()
        all[account.rawValue] = value.isEmpty ? nil : value
        write(all)
    }

    static func delete(_ account: Account) {
        var all = load()
        all[account.rawValue] = nil
        write(all)
    }

    private static func load() -> [String: String] {
        guard let data = try? Data(contentsOf: fileURL),
              let dict = try? JSONDecoder().decode([String: String].self, from: data)
        else { return [:] }
        // Repair permissions if the file ever landed with looser ones.
        enforcePerms()
        return dict
    }

    private static func write(_ dict: [String: String]) {
        try? FileManager.default.createDirectory(
            at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        try? enc.encode(dict).write(to: fileURL, options: .atomic)
        enforcePerms()
    }

    private static func enforcePerms() {
        try? FileManager.default.setAttributes(
            [.posixPermissions: 0o600], ofItemAtPath: fileURL.path)
    }
}
