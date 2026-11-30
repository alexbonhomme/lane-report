import Foundation

struct GitHubConfig: Codable {
    var enabled = false
}

struct ForgejoConfig: Codable {
    var enabled = false
    var baseURL = "https://git.abc-lab.dev"
}

struct CloudflareConfig: Codable {
    var enabled = false
    var accountID = ""
}

struct AppConfig: Codable {
    var github = GitHubConfig()
    var forgejo = ForgejoConfig()
    var cloudflare = CloudflareConfig()
    var watched: [WatchedItem] = []
    var pollInterval: TimeInterval = 60
    var notificationsEnabled = true
}
