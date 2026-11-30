import Foundation

enum ProviderKind: String, Codable, CaseIterable {
    case github, forgejo, cloudflare

    var displayName: String {
        switch self {
        case .github: "GitHub Actions"
        case .forgejo: "Forgejo Actions"
        case .cloudflare: "Cloudflare Workers"
        }
    }
}

enum RunStatus: String, Codable {
    case success, failure, running, queued, cancelled, neutral

    /// Rank for worst-of aggregation. Higher = worse.
    var severity: Int {
        switch self {
        case .failure: 3
        case .running, .queued: 1
        case .success, .cancelled, .neutral: 0
        }
    }
}

/// A repo or worker script the user chose to monitor.
struct WatchedItem: Codable, Identifiable, Hashable {
    let provider: ProviderKind
    /// `owner/repo` for git providers, script name for Cloudflare.
    let id: String
    /// Cloudflare script tag, needed for Workers Builds lookups.
    var tag: String?
    var displayName: String

    var key: String { "\(provider.rawValue):\(id)" }
}

/// Latest state fetched for one watched item.
struct RunInfo {
    var status: RunStatus
    var workflow: String?
    var branch: String?
    var commitSHA: String?
    var url: URL?
    var runNumber: Int?
    var updatedAt: Date?
    /// Secondary line, e.g. CF deployment version or build outcome detail.
    var detail: String?
}

struct ItemReport: Identifiable {
    let item: WatchedItem
    var run: RunInfo?
    var error: String?

    var id: String { item.key }

    /// Status used for aggregation and icon coloring.
    var effectiveStatus: RunStatus {
        if let run { return run.status }
        return error != nil ? .failure : .neutral
    }
}

/// Something a provider offers to watch (used by settings discovery).
struct DiscoverableItem: Identifiable, Hashable {
    let provider: ProviderKind
    let id: String
    var tag: String?
    var displayName: String

    var watchedItem: WatchedItem {
        WatchedItem(provider: provider, id: id, tag: tag, displayName: displayName)
    }
}
