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
            let display_title: String?
            let head_branch: String?
            let head_sha: String?
            let status: String?
            let conclusion: String?
            let html_url: String?
            let run_number: Int?
            let event: String?
            let actor: Actor?
            let run_started_at: Date?
            let updated_at: Date?

            struct Actor: Decodable { let login: String? }
        }
    }

    struct JobsResponse: Decodable {
        let jobs: [Job]

        struct Job: Decodable {
            let id: Int
            let name: String
            let status: String?
            let conclusion: String?
            let started_at: Date?
            let completed_at: Date?
            let html_url: String?

            var duration: TimeInterval? {
                guard let start = started_at, let end = completed_at else { return nil }
                return end.timeIntervalSince(start)
            }
        }
    }

    struct Workflows: Decodable {
        let total_count: Int
        let workflows: [Workflow]

        struct Workflow: Decodable {
            let id: Int
            let name: String?
            let state: String?
        }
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

    /// Latest-run endpoint for a lane — scoped to one workflow when the
    /// item carries a workflow id, otherwise the repo's runs overall.
    static func runsPath(for item: WatchedItem) -> String {
        if let workflow = item.workflow {
            return "/repos/\(item.id)/actions/workflows/\(workflow)/runs"
        }
        return "/repos/\(item.id)/actions/runs"
    }

    private func report(for item: WatchedItem) async -> ItemReport {
        do {
            let url = try APIClientDefaults.url(
                base, Self.runsPath(for: item),
                query: ["per_page": "1"])
            let runs: WorkflowRuns = try await client.get(url, headers: headers)
            guard let latest = runs.workflow_runs.first else {
                return ItemReport(item: item, run: RunInfo(status: .neutral, detail: "no runs"))
            }
            return ItemReport(item: item, run: RunInfo(
                status: Self.mapStatus(status: latest.status, conclusion: latest.conclusion),
                runID: latest.id,
                workflow: latest.name,
                branch: latest.head_branch,
                commitSHA: latest.head_sha.map { String($0.prefix(7)) },
                url: latest.html_url.flatMap(URL.init),
                runNumber: latest.run_number,
                updatedAt: latest.updated_at ?? latest.run_started_at,
                durationSeconds: latest.run_started_at
                    .flatMap { s in latest.updated_at.map { $0.timeIntervalSince(s) } },
                event: latest.event,
                actor: latest.actor?.login,
                title: latest.display_title))
        } catch {
            return ItemReport(item: item, error: error.localizedDescription)
        }
    }

    func jobs(for item: WatchedItem, runID: Int) async throws -> [JobInfo] {
        let url = try APIClientDefaults.url(
            base, "/repos/\(item.id)/actions/runs/\(runID)/jobs",
            query: ["per_page": "50"])
        let res: JobsResponse = try await client.get(url, headers: headers)
        return res.jobs.map { job in
            JobInfo(id: job.id, name: job.name,
                    status: Self.mapStatus(status: job.status, conclusion: job.conclusion),
                    url: job.html_url.flatMap(URL.init),
                    durationSeconds: job.duration)
        }
    }

    func discover() async throws -> [DiscoverableItem] {
        let url = try APIClientDefaults.url(
            base, "/user/repos",
            query: ["affiliation": "owner,collaborator,organization_member",
                    "per_page": "100", "sort": "pushed"])
        let repos: [Repo] = try await client.get(url, headers: headers)
        return try await withThrowingTaskGroup(of: [DiscoverableItem].self) { group in
            for repo in repos {
                group.addTask {
                    do {
                        let wurl = try APIClientDefaults.url(
                            self.base, "/repos/\(repo.full_name)/actions/workflows",
                            query: ["per_page": "100"])
                        let wf: Workflows = try await self.client.get(wurl, headers: self.headers)
                        guard wf.total_count > 0 else { return [] }
                        // Repo lane (latest run anywhere) plus one lane
                        // per active workflow — release runs otherwise
                        // hide behind newer CI runs on the repo lane.
                        var items = [DiscoverableItem(
                            provider: .github, id: repo.full_name,
                            displayName: repo.full_name)]
                        for w in wf.workflows where w.state == "active" {
                            items.append(DiscoverableItem(
                                provider: .github, id: repo.full_name,
                                workflow: String(w.id),
                                displayName: "\(repo.full_name) · \(w.name ?? String(w.id))"))
                        }
                        return items
                    } catch { return [] }
                }
            }
            var out: [DiscoverableItem] = []
            for try await items in group { out += items }
            return out.sorted { ($0.id, $0.displayName) < ($1.id, $1.displayName) }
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
