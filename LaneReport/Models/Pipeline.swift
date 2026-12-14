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

    /// In-flight work — the run is still live (waiting for or on a
    /// runner). Providers freeze `updatedAt` for the whole wait, so an
    /// active lane must not lose freshness ranking to finished runs.
    var isActive: Bool { self == .running || self == .queued }
}

/// A repo or worker script the user chose to monitor.
struct WatchedItem: Codable, Identifiable, Hashable {
    let provider: ProviderKind
    /// `owner/repo` for git providers, script name for Cloudflare.
    let id: String
    /// Cloudflare script tag, needed for Workers Builds lookups.
    var tag: String?
    /// GitHub workflow id — scopes the lane to that workflow's runs;
    /// nil watches the repo's latest run across all workflows.
    var workflow: String?
    var displayName: String

    var key: String {
        var k = "\(provider.rawValue):\(id)"
        if let workflow { k += ":\(workflow)" }
        return k
    }
}

/// Latest state fetched for one watched item.
struct RunInfo {
    var status: RunStatus
    /// Provider run id — needed to fetch jobs (GitHub).
    var runID: Int?
    var workflow: String?
    var branch: String?
    var commitSHA: String?
    var url: URL?
    var runNumber: Int?
    var updatedAt: Date?
    var durationSeconds: TimeInterval?
    var event: String?
    var actor: String?
    /// Commit message / display title.
    var title: String?
    /// Secondary line, e.g. CF deployment version or build outcome detail.
    var detail: String?
}

/// One job/stage of a run (GitHub only — Forgejo exposes no jobs API).
struct JobInfo: Identifiable {
    let id: Int
    let name: String
    let status: RunStatus
    var url: URL?
    var durationSeconds: TimeInterval?
}

extension TimeInterval {
    /// "45s", "2m 5s", "1h 3m" — for run/job durations.
    var shortFormatted: String {
        let total = Int(self.rounded())
        if total < 60 { return "\(total)s" }
        if total < 3600 {
            let m = total / 60, s = total % 60
            return s > 0 ? "\(m)m \(s)s" : "\(m)m"
        }
        let h = total / 3600, m = (total % 3600) / 60
        return m > 0 ? "\(h)h \(m)m" : "\(h)h"
    }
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
    /// GitHub workflow id — the item watches one workflow, not the repo.
    var workflow: String?
    var displayName: String

    var watchedItem: WatchedItem {
        WatchedItem(provider: provider, id: id, tag: tag,
                    workflow: workflow, displayName: displayName)
    }
}
