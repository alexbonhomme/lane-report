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

    /// `GET /repos/{o}/{r}/actions/tasks` — one entry per job
    /// execution, wrapped in `workflow_runs` like the runs list (with
    /// the same bare-array fallback). `name` is the job name and
    /// `run_number` the run's index_in_repo, not its global id.
    struct TaskList: Decodable {
        let tasks: [Task]

        private enum CodingKeys: String, CodingKey { case workflow_runs }

        init(from decoder: Decoder) throws {
            if let c = try? decoder.container(keyedBy: CodingKeys.self),
               let arr = try c.decodeIfPresent([Task].self, forKey: .workflow_runs) {
                tasks = arr
            } else {
                tasks = try [Task](from: decoder)
            }
        }
    }

    struct Task: Decodable {
        let id: Int
        let name: String?
        let run_number: Int?
        let status: String?
        let url: String?
        let created_at: Date?
        let updated_at: Date?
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
                // The task list joins on the run's index_in_repo, not
                // its global id — carry it as runID for `jobs(for:)`.
                runID: latest.number ?? latest.id,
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

    /// No `runs/{id}/jobs` endpoint exists, but the repo task list
    /// holds every job execution — `runID` is the run's index_in_repo
    /// (see `report`), which tasks carry as `run_number`. Entries come
    /// back newest-first, so paging stops once numbers drop below it.
    func jobs(for item: WatchedItem, runID: Int) async throws -> [JobInfo] {
        var tasks: [Task] = []
        for page in 1...3 {
            let url = try APIClientDefaults.url(
                base, "/api/v1/repos/\(item.id)/actions/tasks",
                query: ["limit": "50", "page": "\(page)"])
            let list: TaskList = try await client.get(url, headers: headers)
            tasks += list.tasks
            if list.tasks.count < 50
                || list.tasks.contains(where: { ($0.run_number ?? 0) < runID }) {
                break
            }
        }
        return Self.jobs(in: tasks, for: runID)
    }

    /// Keep the run's tasks only, dedupe re-run attempts (newest task
    /// id wins per job name) and emit oldest-first to mirror job order.
    static func jobs(in tasks: [Task], for runNumber: Int) -> [JobInfo] {
        var byName: [String: Task] = [:]
        for t in tasks where t.run_number == runNumber {
            let key = t.name ?? "#\(t.id)"
            if let existing = byName[key], existing.id > t.id { continue }
            byName[key] = t
        }
        return byName.values.sorted { $0.id < $1.id }.map { t in
            JobInfo(id: t.id,
                    name: t.name ?? "job \(t.id)",
                    status: mapStatus(status: t.status, conclusion: nil),
                    url: t.url.flatMap(URL.init),
                    durationSeconds: taskDuration(t))
        }
    }

    /// A task is created on dispatch and updated on completion — the
    /// delta is the job's wall-clock once it reaches a final state.
    private static func taskDuration(_ t: Task) -> TimeInterval? {
        switch t.status {
        case "success", "failure", "cancelled", "skipped": break
        default: return nil
        }
        guard let start = t.created_at, let end = t.updated_at else { return nil }
        let d = end.timeIntervalSince(start)
        return d > 0 ? d : nil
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
