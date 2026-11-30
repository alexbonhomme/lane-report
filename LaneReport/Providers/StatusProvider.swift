import Foundation

protocol StatusProvider: Sendable {
    var kind: ProviderKind { get }
    /// Fetch latest run/deploy info for each watched item of this provider.
    func reports(for items: [WatchedItem]) async throws -> [ItemReport]
    /// List things this provider can watch (repos with Actions, worker scripts).
    func discover() async throws -> [DiscoverableItem]
    /// Jobs/stages of one run — GitHub only for now; Forgejo exposes no
    /// jobs API on v15, Cloudflare deployments have no job concept.
    func jobs(for item: WatchedItem, runID: Int) async throws -> [JobInfo]
}

extension StatusProvider {
    func jobs(for item: WatchedItem, runID: Int) async throws -> [JobInfo] { [] }
}
