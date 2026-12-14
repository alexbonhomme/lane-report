import Foundation

struct CloudflareProvider: StatusProvider {
    let kind = ProviderKind.cloudflare
    let accountID: String
    let token: String
    private let client = HTTPClient()
    private let base = "https://api.cloudflare.com/client/v4"

    /// Every v4 response is wrapped: {result, success, errors, messages}.
    struct Envelope<T: Decodable>: Decodable {
        let result: T?
        let success: Bool?
        let errors: [Err]?

        struct Err: Decodable { let code: Int?; let message: String? }
    }

    struct Script: Decodable {
        let id: String
        let tag: String?
        let modified_on: Date?
    }

    struct Deployments: Decodable {
        let deployments: [Deployment]

        struct Deployment: Decodable {
            let id: String
            let created_on: Date?
            let source: String?
            let versions: [Version]?
        }

        struct Version: Decodable {
            let version_id: String
            let percentage: Double?
        }
    }

    struct Build: Decodable {
        let build_uuid: String
        let build_outcome: String?
        let status: String?
        let created_on: Date?
        let build_trigger_metadata: Trigger?

        struct Trigger: Decodable {
            let branch: String?
            let commit_hash: String?
            let commit_message: String?
        }
    }

    private var headers: [String: String] { ["Authorization": "Bearer \(token)"] }

    func discover() async throws -> [DiscoverableItem] {
        let scripts = try await listScripts()
        return scripts.map {
            DiscoverableItem(provider: .cloudflare, id: $0.id, tag: $0.tag,
                             displayName: $0.id)
        }.sorted { $0.id < $1.id }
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
            async let latestDeployment = self.latestDeployment(script: item.id)
            async let latestBuild = self.latestBuild(tag: item.tag)
            let deployment = try await latestDeployment
            let build = try await latestBuild

            var run = RunInfo(status: .neutral)
            if let deployment {
                run.url = URL(string: "https://dash.cloudflare.com/\(accountID)/workers/services/view/\(item.id)/production")
                let version = deployment.versions?.first?.version_id.prefix(8) ?? deployment.id.prefix(8)
                let pct = deployment.versions?.first.map { $0.percentage ?? 100 } ?? 100
                run.detail = "v\(version) · \(Int(pct))% · \(deployment.source ?? "deploy")"
                run.status = .success // a live deployment exists
            }
            if let build {
                // A failed build overrides the "still serving old version" state.
                run.status = Self.mapBuildOutcome(build.build_outcome, status: build.status)
                run.workflow = "build"
                run.branch = build.build_trigger_metadata?.branch
                run.commitSHA = build.build_trigger_metadata?.commit_hash.map { String($0.prefix(7)) }
                if run.status == .failure {
                    run.detail = "build failed\(deployment != nil ? " — previous version still live" : "")"
                }
            } else if deployment == nil {
                run = RunInfo(status: .neutral, detail: "no deployments")
            }
            // The build drives the status when present — its timestamp
            // is what "latest build" ranking should see.
            run.updatedAt = build?.created_on ?? deployment?.created_on
            return ItemReport(item: item, run: run)
        } catch {
            return ItemReport(item: item, error: error.localizedDescription)
        }
    }

    private func listScripts() async throws -> [Script] {
        let url = try APIClientDefaults.url(base, "/accounts/\(accountID)/workers/scripts")
        let env: Envelope<[Script]> = try await client.get(url, headers: headers)
        return env.result ?? []
    }

    private func latestDeployment(script name: String) async throws -> Deployments.Deployment? {
        let url = try APIClientDefaults.url(
            base, "/accounts/\(accountID)/workers/scripts/\(name)/deployments",
            query: ["per_page": "1"])
        let env: Envelope<Deployments> = try await client.get(url, headers: headers)
        return env.result?.deployments.first
    }

    private func latestBuild(tag: String?) async throws -> Build? {
        guard let tag, !tag.isEmpty else { return nil }
        do {
            let url = try APIClientDefaults.url(
                base, "/accounts/\(accountID)/builds/workers/\(tag)/builds",
                query: ["per_page": "1"])
            let env: Envelope<[Build]> = try await client.get(url, headers: headers)
            return env.result?.first
        } catch APIError.http(401, _), APIError.http(403, _) {
            // Account-owned token or missing permission — builds unsupported.
            return nil
        }
    }

    static func mapBuildOutcome(_ outcome: String?, status: String?) -> RunStatus {
        if let outcome {
            switch outcome {
            case "success": return .success
            case "fail": return .failure
            case "cancelled", "terminated": return .cancelled
            case "skipped": return .neutral
            default: break
            }
        }
        switch status {
        case "in_progress": return .running
        case "queued": return .queued
        default: return .neutral
        }
    }
}
