import Foundation

struct ForgejoProvider: StatusProvider {
    let kind = ProviderKind.forgejo
    let base: String
    let token: String
    private let client = HTTPClient()

    /// Forgejo's list endpoint wraps runs in `workflow_runs`, but some
    /// versions return a bare array — accept both.
    struct RunList: Decodable {
        let runs: [Run]

        private enum CodingKeys: String, CodingKey { case workflow_runs }

        init(from decoder: Decoder) throws {
            if let c = try? decoder.container(keyedBy: CodingKeys.self),
               let arr = try c.decodeIfPresent([Run].self, forKey: .workflow_runs) {
                runs = arr
            } else {
                runs = try [Run](from: decoder)
            }
        }
    }

    /// Field spellings differ across Forgejo versions — decode loosely.
    /// Verified against Forgejo 15 (`git.abc-lab.dev`): status, title,
    /// prettyref, commit_sha, workflow_id, index_in_repo, started, stopped,
    /// created, updated, html_url.
    struct Run: Decodable {
        let id: Int
        let status: String?
        let conclusion: String?
        let html_url: String?
        let name: String?
        let title: String?
        let display_title: String?
        let workflow_id: String?
        let prettyref: String?
        let head_branch: String?
        let head_sha: String?
        let commit_sha: String?
        let run_number: Int?
        let index_in_repo: Int?
        let run_started_at: Date?
        let started: Date?
        let stopped: Date?
        let created: Date?
        let updated: Date?
        let created_at: Date?
        let updated_at: Date?
        /// Nanoseconds (e.g. 31000000000 = 31 s).
        let duration: Int?
        let event: String?
        let trigger_user: TriggerUser?

        struct TriggerUser: Decodable { let login: String? }

        var branch: String? { prettyref ?? head_branch }
        var sha: String? { head_sha ?? commit_sha }
        var number: Int? { run_number ?? index_in_repo }
        var workflow: String? { name ?? workflow_id }
        var label: String? { display_title ?? title }
        var stamp: Date? {
            updated ?? updated_at ?? stopped ?? started ?? run_started_at ?? created ?? created_at
        }
    }

    struct Repo: Decodable {
        let full_name: String
        let name: String
        let has_actions: Bool?
    }

    private var headers: [String: String] {
        ["Authorization": "token \(token)"]
    }

    func reports(for items: [WatchedItem]) async throws -> [ItemReport] {
        await withTaskGroup(of: ItemReport.self) { group in
            for item in items {
                group.addTask { await self.report(for: item) }
            }
            var out: [ItemReport] = []
            for await r in group { out.append(r) }
            return out
        }
    }

    private func report(for item: WatchedItem) async -> ItemReport {
        do {
            let url = try APIClientDefaults.url(
                base, "/api/v1/repos/\(item.id)/actions/runs",
                query: ["limit": "1"])
            let list: RunList = try await client.get(url, headers: headers)
            guard let latest = list.runs.first else {
                return ItemReport(item: item, run: RunInfo(status: .neutral, detail: "no runs"))
            }
            return ItemReport(item: item, run: RunInfo(
                status: Self.mapStatus(status: latest.status, conclusion: latest.conclusion),
                runID: latest.id,
                workflow: latest.workflow,
                branch: latest.branch,
                commitSHA: latest.sha.map { String($0.prefix(7)) },
                url: latest.html_url.flatMap(URL.init),
                runNumber: latest.number,
                updatedAt: latest.stamp,
                durationSeconds: latest.duration.map { Double($0) / 1_000_000_000 },
                event: latest.event,
                actor: latest.trigger_user?.login,
                title: latest.label.map { String($0.prefix(80)) }))
        } catch {
            return ItemReport(item: item, error: error.localizedDescription)
        }
    }

    func discover() async throws -> [DiscoverableItem] {
        let url = try APIClientDefaults.url(
            base, "/api/v1/user/repos", query: ["limit": "100"])
        let repos: [Repo] = try await client.get(url, headers: headers)
        return repos
            .filter { $0.has_actions == true }
            .map { DiscoverableItem(provider: .forgejo, id: $0.full_name,
                                    displayName: $0.full_name) }
            .sorted { $0.id < $1.id }
    }

    static func mapStatus(status: String?, conclusion: String?) -> RunStatus {
        // Forgejo puts the outcome in `status` (waiting/running/success/failure/
        // cancelled/skipped/blocked); `conclusion` may echo it on newer versions.
        switch conclusion ?? status {
        case "success": return .success
        case "failure": return .failure
        case "cancelled": return .cancelled
        case "running": return .running
        case "waiting", "requested", "pending", "blocked": return .queued
        default: return .neutral
        }
    }
}
