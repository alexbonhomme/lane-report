import XCTest

@MainActor
final class AppStateTests: XCTestCase {
    private var savedConfigURL: URL!
    private var savedSecretsURL: URL!
    private var tmpDir: URL!

    override func setUp() {
        super.setUp()
        savedConfigURL = ConfigStore.fileURL
        savedSecretsURL = SecretsStore.fileURL
        tmpDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("lanereport-tests-\(UUID().uuidString)")
        ConfigStore.fileURL = tmpDir.appendingPathComponent("config.json")
        SecretsStore.fileURL = tmpDir.appendingPathComponent("secrets.json")
    }

    override func tearDown() {
        ConfigStore.fileURL = savedConfigURL
        SecretsStore.fileURL = savedSecretsURL
        try? FileManager.default.removeItem(at: tmpDir)
        super.tearDown()
    }

    private func makeState() -> AppState {
        AppState(skipSideEffects: true)
    }

    private func report(_ name: String, _ status: RunStatus,
                        updatedAt: Date? = nil) -> ItemReport {
        ItemReport(
            item: WatchedItem(provider: .github, id: name, displayName: name),
            run: RunInfo(status: status, updatedAt: updatedAt))
    }

    func testOverallWithNoReportsIsNeutral() {
        XCTAssertEqual(makeState().overall, .neutral)
    }

    func testOverallPicksWorstStatus() {
        let s = makeState()
        s.reports = [report("a", .success), report("b", .running)]
        XCTAssertEqual(s.overall, .running)
        s.reports.append(report("c", .failure))
        XCTAssertEqual(s.overall, .failure)
        s.reports = [report("a", .queued), report("b", .neutral)]
        XCTAssertEqual(s.overall, .queued)
    }

    func testIconStatusDefaultsToLatestBuild() {
        let s = makeState()
        s.reports = [
            report("old-fail", .failure, updatedAt: Date(timeIntervalSinceNow: -3600)),
            report("new-ok", .success, updatedAt: Date(timeIntervalSinceNow: -60)),
        ]
        XCTAssertEqual(s.iconStatus, .success)
        s.reports = [
            report("old-ok", .success, updatedAt: Date(timeIntervalSinceNow: -3600)),
            report("new-fail", .failure, updatedAt: Date(timeIntervalSinceNow: -60)),
        ]
        XCTAssertEqual(s.iconStatus, .failure)
    }

    /// A queued/running lane's updatedAt freezes while it waits, so a
    /// finished lane that updated more recently must not hide it —
    /// observed 2026-12-14: a 12-min queued run lost the lamp to a
    /// green lane whose run finished 4 min after the enqueue.
    func testIconStatusLatestPrefersActiveRunOverFresherCompleted() {
        let s = makeState()
        s.reports = [
            report("queued", .queued, updatedAt: Date(timeIntervalSinceNow: -600)),
            report("fresh-ok", .success, updatedAt: Date(timeIntervalSinceNow: -60)),
        ]
        XCTAssertEqual(s.iconStatus, .queued)
        s.reports = [
            report("running", .running, updatedAt: Date(timeIntervalSinceNow: -3600)),
            report("fresh-fail", .failure, updatedAt: Date(timeIntervalSinceNow: -60)),
        ]
        XCTAssertEqual(s.iconStatus, .running)
    }

    func testIconStatusLatestRanksActiveRunsByUpdatedAt() {
        let s = makeState()
        s.reports = [
            report("old-queued", .queued, updatedAt: Date(timeIntervalSinceNow: -600)),
            report("new-running", .running, updatedAt: Date(timeIntervalSinceNow: -60)),
            report("fresh-ok", .success, updatedAt: Date(timeIntervalSinceNow: -30)),
        ]
        XCTAssertEqual(s.iconStatus, .running)
    }

    func testIconStatusWorstModeKeepsSeverityAggregation() {
        let s = makeState()
        s.config.iconStatusMode = .worst
        s.reports = [
            report("old-fail", .failure, updatedAt: Date(timeIntervalSinceNow: -3600)),
            report("new-ok", .success, updatedAt: Date(timeIntervalSinceNow: -60)),
        ]
        XCTAssertEqual(s.iconStatus, .failure)
    }

    func testIconStatusLatestSurfacesErrorsWhenNoRunsAreDated() {
        let s = makeState()
        s.reports = [ItemReport(
            item: WatchedItem(provider: .github, id: "x", displayName: "x"),
            error: "boom")]
        XCTAssertEqual(s.iconStatus, .failure)
    }

    func testIconStatusLatestPrefersDatedRunOverError() {
        let s = makeState()
        s.reports = [
            report("ok", .success, updatedAt: Date(timeIntervalSinceNow: -60)),
            ItemReport(item: WatchedItem(provider: .github, id: "x", displayName: "x"),
                       error: "boom"),
        ]
        XCTAssertEqual(s.iconStatus, .success)
    }

    func testHasProvidersReflectsEnabledFlags() {
        let s = makeState()
        XCTAssertFalse(s.hasProviders)
        s.config.forgejo.enabled = true
        XCTAssertTrue(s.hasProviders)
    }

    func testToggleWatchedAddsWithoutDuplicates() {
        let s = makeState()
        let item = DiscoverableItem(provider: .github, id: "o/r", displayName: "o/r")
        s.toggleWatched(item, watched: true)
        s.toggleWatched(item, watched: true)
        XCTAssertEqual(s.config.watched.count, 1)
        XCTAssertTrue(s.isWatched(item))
        s.toggleWatched(item, watched: false)
        XCTAssertTrue(s.config.watched.isEmpty)
        XCTAssertFalse(s.isWatched(item))
    }

    func testWatchedItemsAreKeyedByProviderAndId() {
        let s = makeState()
        let gh = DiscoverableItem(provider: .github, id: "same", displayName: "same")
        let fj = DiscoverableItem(provider: .forgejo, id: "same", displayName: "same")
        s.toggleWatched(gh, watched: true)
        XCTAssertFalse(s.isWatched(fj),
                       "github:same and forgejo:same are different watch entries")
    }

    func testSortReportsFailuresFirstThenAlphabetical() {
        let sorted = AppState.sortReports([
            report("zeta", .success),
            report("beta", .failure),
            report("alpha", .failure),
            report("mid", .running),
        ])
        XCTAssertEqual(sorted.map(\.item.displayName),
                       ["alpha", "beta", "mid", "zeta"])
    }

    func testSaveTokenRoundTripsThroughResolver() {
        let s = makeState()
        XCTAssertFalse(s.hasToken(.github))
        s.saveToken(.github, "abc")
        XCTAssertTrue(s.hasToken(.github))
        XCTAssertEqual(SecretsStore.read(.github), "abc")
    }

    func testJobsWithoutRunIDReturnsEmpty() async throws {
        let s = makeState()
        let jobs = try await s.jobs(for: report("a", .success))
        XCTAssertTrue(jobs.isEmpty)
    }
}
