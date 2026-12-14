import XCTest

final class ModelUtilTests: XCTestCase {

    func testWatchedItemKeyIncludesProvider() {
        let a = WatchedItem(provider: .github, id: "o/r", displayName: "o/r")
        let b = WatchedItem(provider: .forgejo, id: "o/r", displayName: "o/r")
        XCTAssertEqual(a.key, "github:o/r")
        XCTAssertEqual(b.key, "forgejo:o/r")
        XCTAssertNotEqual(a.key, b.key,
                          "same repo id on different providers must not collide")
    }

    func testDiscoverableItemConversionPreservesTag() {
        let d = DiscoverableItem(provider: .cloudflare, id: "worker",
                                 tag: "tag-9", displayName: "worker")
        let w = d.watchedItem
        XCTAssertEqual(w.provider, .cloudflare)
        XCTAssertEqual(w.id, "worker")
        XCTAssertEqual(w.tag, "tag-9")
        XCTAssertEqual(w.key, "cloudflare:worker")
    }

    func testWatchedItemKeyIncludesWorkflow() {
        let repo = WatchedItem(provider: .github, id: "o/r", displayName: "o/r")
        let wf = WatchedItem(provider: .github, id: "o/r", workflow: "42",
                             displayName: "o/r · Release")
        XCTAssertEqual(repo.key, "github:o/r")
        XCTAssertEqual(wf.key, "github:o/r:42")
        XCTAssertNotEqual(repo.key, wf.key,
                          "repo and workflow lanes must not collide")
    }

    func testDiscoverableItemConversionPreservesWorkflow() {
        let d = DiscoverableItem(provider: .github, id: "o/r", workflow: "42",
                                 displayName: "o/r · Release")
        let w = d.watchedItem
        XCTAssertEqual(w.workflow, "42")
        XCTAssertEqual(w.key, "github:o/r:42")
    }

    func testGitHubRunsPathScopesToWorkflow() {
        let repo = WatchedItem(provider: .github, id: "o/r", displayName: "o/r")
        let wf = WatchedItem(provider: .github, id: "o/r", workflow: "42",
                             displayName: "o/r · Release")
        XCTAssertEqual(GitHubProvider.runsPath(for: repo), "/repos/o/r/actions/runs")
        XCTAssertEqual(GitHubProvider.runsPath(for: wf),
                       "/repos/o/r/actions/workflows/42/runs")
    }

    func testItemReportIDMatchesItemKey() {
        let item = WatchedItem(provider: .github, id: "o/r", displayName: "x")
        XCTAssertEqual(ItemReport(item: item).id, "github:o/r")
    }

    func testProviderKindDisplayNames() {
        XCTAssertEqual(ProviderKind.github.displayName, "GitHub Actions")
        XCTAssertEqual(ProviderKind.forgejo.displayName, "Forgejo Actions")
        XCTAssertEqual(ProviderKind.cloudflare.displayName, "Cloudflare Workers")
    }

    func testISO8601ParserRejectsGarbage() {
        XCTAssertNil(ISO8601Parser.parse("not a date"))
        XCTAssertNil(ISO8601Parser.parse(""))
        XCTAssertNil(ISO8601Parser.parse("2026-13-99T99:99:99Z"))
    }

    func testISO8601ParserIsStableAcrossFormats() throws {
        // ISO8601DateFormatter truncates fractions to milliseconds —
        // assert the value it actually produces, not microsecond math.
        let plain = try XCTUnwrap(ISO8601Parser.parse("2026-11-30T10:00:00Z"))
        let frac = try XCTUnwrap(ISO8601Parser.parse("2026-11-30T10:00:00.500000Z"))
        XCTAssertEqual(frac.timeIntervalSince(plain), 0.5, accuracy: 0.001)
    }

    func testShortFormattedEdgeCases() {
        XCTAssertEqual(TimeInterval(0).shortFormatted, "0s")
        XCTAssertEqual(TimeInterval(59).shortFormatted, "59s")
        XCTAssertEqual(TimeInterval(61).shortFormatted, "1m 1s")
        XCTAssertEqual(TimeInterval(3599).shortFormatted, "59m 59s")
        XCTAssertEqual(TimeInterval(3601).shortFormatted, "1h")
        XCTAssertEqual(TimeInterval(7320).shortFormatted, "2h 2m")
    }
}
