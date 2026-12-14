import Foundation

struct GitHubConfig: Codable {
    var enabled = false

    init() {}

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        enabled = try c.decodeIfPresent(Bool.self, forKey: .enabled) ?? false
    }
}

struct ForgejoConfig: Codable {
    var enabled = false
    var baseURL = "https://git.abc-lab.dev"

    init() {}

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        enabled = try c.decodeIfPresent(Bool.self, forKey: .enabled) ?? false
        baseURL = try c.decodeIfPresent(String.self, forKey: .baseURL) ?? "https://git.abc-lab.dev"
    }
}

struct CloudflareConfig: Codable {
    var enabled = false
    var accountID = ""

    init() {}

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        enabled = try c.decodeIfPresent(Bool.self, forKey: .enabled) ?? false
        accountID = try c.decodeIfPresent(String.self, forKey: .accountID) ?? ""
    }
}

/// What the menu-bar lamp reflects.
enum IconStatusMode: String, Codable {
    /// State of the most recently updated run across all lanes.
    case latest
    /// Worst status across lanes — one red lane keeps the lamp red.
    case worst
}

struct AppConfig: Codable {
    var github = GitHubConfig()
    var forgejo = ForgejoConfig()
    var cloudflare = CloudflareConfig()
    var watched: [WatchedItem] = []
    var pollInterval: TimeInterval = 60
    var notificationsEnabled = true
    var iconStatusMode: IconStatusMode = .latest

    init() {}

    /// Missing keys fall back to defaults — config files predate fields
    /// like `iconStatusMode`, and synthesized decoding throws keyNotFound,
    /// which would make `ConfigStore.load` reset the whole config.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        github = try c.decodeIfPresent(GitHubConfig.self, forKey: .github) ?? GitHubConfig()
        forgejo = try c.decodeIfPresent(ForgejoConfig.self, forKey: .forgejo) ?? ForgejoConfig()
        cloudflare = try c.decodeIfPresent(CloudflareConfig.self, forKey: .cloudflare) ?? CloudflareConfig()
        watched = try c.decodeIfPresent([WatchedItem].self, forKey: .watched) ?? []
        pollInterval = try c.decodeIfPresent(TimeInterval.self, forKey: .pollInterval) ?? 60
        notificationsEnabled = try c.decodeIfPresent(Bool.self, forKey: .notificationsEnabled) ?? true
        iconStatusMode = try c.decodeIfPresent(IconStatusMode.self, forKey: .iconStatusMode) ?? .latest
    }
}
