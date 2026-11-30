import Foundation

struct GitHubProvider: StatusProvider {
    let kind = ProviderKind.github
    let token: String
    private let client = HTTPClient()
    private let base = "https://api.github.com"

    struct WorkflowRuns: Decodable {
        let workflow_runs: [Run]

        struct Run: Decodable {
            let id: Int
            let name: String?
            let head_branch: String?
            let head_sha: String?
            let status: String?
            let conclusion: String?
            let html_url: String?
            let run_number: Int?
            let run_started_at: Date?
            let updated_at: Date?
        }
    }

    struct Workflows: Decodable {
        let total_count: Int
    }

    struct Repo: Decodable {
        let full_name: String
        let name: String
    }

    private var headers: [String: String] {
        ["Authorization": "Bearer \(token)", "X-GitHub-Api-Version": "2022-11-28"]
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
                base, "/repos/\(item.id)/actions/runs",
                query: ["per_page": "1"])
            let runs: WorkflowRuns = try await client.get(url, headers: headers)
            guard let latest = runs.workflow_runs.first else {
                return ItemReport(item: item, run: RunInfo(status: .neutral, detail: "no runs"))
            }
            return ItemReport(item: item, run: RunInfo(
                status: Self.mapStatus(status: latest.status, conclusion: latest.conclusion),
                workflow: latest.name,
                branch: latest.head_branch,
                commitSHA: latest.head_sha.map { String($0.prefix(7)) },
                url: latest.html_url.flatMap(URL.init),
                runNumber: latest.run_number,
                updatedAt: latest.updated_at ?? latest.run_started_at))
        } catch {
            return ItemReport(item: item, error: error.localizedDescription)
        }
    }

    func discover() async throws -> [DiscoverableItem] {
        let url = try APIClientDefaults.url(
            base, "/user/repos",
            query: ["affiliation": "owner,collaborator,organization_member",
                    "per_page": "100", "sort": "pushed"])
        let repos: [Repo] = try await client.get(url, headers: headers)
        return try await withThrowingTaskGroup(of: DiscoverableItem?.self) { group in
            for repo in repos {
                group.addTask {
                    do {
                        let wurl = try APIClientDefaults.url(
                            self.base, "/repos/\(repo.full_name)/actions/workflows",
                            query: ["per_page": "1"])
                        let wf: Workflows = try await self.client.get(wurl, headers: self.headers)
                        guard wf.total_count > 0 else { return nil }
                        return DiscoverableItem(provider: .github, id: repo.full_name,
                                                displayName: repo.full_name)
                    } catch { return nil }
                }
            }
            var out: [DiscoverableItem] = []
            for try await item in group {
                if let item { out.append(item) }
            }
            return out.sorted { $0.id < $1.id }
        }
    }

    static func mapStatus(status: String?, conclusion: String?) -> RunStatus {
        switch status {
        case "in_progress", "pending", "requested", "waiting": return .running
        case "queued": return .queued
        case "completed":
            switch conclusion {
            case "success": return .success
            case "failure", "timed_out", "action_required": return .failure
            case "cancelled": return .cancelled
            default: return .neutral
            }
        default: return .neutral
        }
    }
}
