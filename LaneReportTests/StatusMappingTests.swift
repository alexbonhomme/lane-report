import XCTest

final class StatusMappingTests: XCTestCase {

    func testGitHubMapping() {
        XCTAssertEqual(GitHubProvider.mapStatus(status: "completed", conclusion: "success"), .success)
        XCTAssertEqual(GitHubProvider.mapStatus(status: "completed", conclusion: "failure"), .failure)
        XCTAssertEqual(GitHubProvider.mapStatus(status: "completed", conclusion: "timed_out"), .failure)
        XCTAssertEqual(GitHubProvider.mapStatus(status: "completed", conclusion: "cancelled"), .cancelled)
        XCTAssertEqual(GitHubProvider.mapStatus(status: "completed", conclusion: "skipped"), .neutral)
        XCTAssertEqual(GitHubProvider.mapStatus(status: "in_progress", conclusion: nil), .running)
        XCTAssertEqual(GitHubProvider.mapStatus(status: "queued", conclusion: nil), .queued)
        XCTAssertEqual(GitHubProvider.mapStatus(status: nil, conclusion: nil), .neutral)
    }

    func testForgejoMapping() {
        XCTAssertEqual(ForgejoProvider.mapStatus(status: "success", conclusion: nil), .success)
        XCTAssertEqual(ForgejoProvider.mapStatus(status: "failure", conclusion: nil), .failure)
        XCTAssertEqual(ForgejoProvider.mapStatus(status: "running", conclusion: nil), .running)
        XCTAssertEqual(ForgejoProvider.mapStatus(status: "waiting", conclusion: nil), .queued)
        XCTAssertEqual(ForgejoProvider.mapStatus(status: "blocked", conclusion: nil), .queued)
        XCTAssertEqual(ForgejoProvider.mapStatus(status: "cancelled", conclusion: nil), .cancelled)
        XCTAssertEqual(ForgejoProvider.mapStatus(status: "skipped", conclusion: nil), .neutral)
        XCTAssertEqual(ForgejoProvider.mapStatus(status: "unknown", conclusion: nil), .neutral)
    }

    func testCloudflareBuildOutcomeMapping() {
        XCTAssertEqual(CloudflareProvider.mapBuildOutcome("success", status: "completed"), .success)
        XCTAssertEqual(CloudflareProvider.mapBuildOutcome("fail", status: "completed"), .failure)
        XCTAssertEqual(CloudflareProvider.mapBuildOutcome("cancelled", status: "completed"), .cancelled)
        XCTAssertEqual(CloudflareProvider.mapBuildOutcome("skipped", status: "completed"), .neutral)
        XCTAssertEqual(CloudflareProvider.mapBuildOutcome(nil, status: "in_progress"), .running)
        XCTAssertEqual(CloudflareProvider.mapBuildOutcome(nil, status: "queued"), .queued)
        XCTAssertEqual(CloudflareProvider.mapBuildOutcome(nil, status: nil), .neutral)
    }

    func testSeverityOrdering() {
        XCTAssertGreaterThan(RunStatus.failure.severity, RunStatus.running.severity)
        XCTAssertGreaterThan(RunStatus.running.severity, RunStatus.success.severity)
        XCTAssertEqual(RunStatus.success.severity, RunStatus.neutral.severity)
    }

    func testReportEffectiveStatus() {
        let item = WatchedItem(provider: .github, id: "a/b", displayName: "a/b")
        XCTAssertEqual(ItemReport(item: item, error: "boom").effectiveStatus, .failure)
        XCTAssertEqual(ItemReport(item: item, run: RunInfo(status: .success)).effectiveStatus, .success)
        XCTAssertEqual(ItemReport(item: item).effectiveStatus, .neutral)
    }

    func testDurationFormatting() {
        XCTAssertEqual(TimeInterval(31).shortFormatted, "31s")
        XCTAssertEqual(TimeInterval(60).shortFormatted, "1m")
        XCTAssertEqual(TimeInterval(150).shortFormatted, "2m 30s")
        XCTAssertEqual(TimeInterval(3600).shortFormatted, "1h")
        XCTAssertEqual(TimeInterval(3720).shortFormatted, "1h 2m")
    }
}
