import XCTest

@MainActor
final class NotificationServiceTests: XCTestCase {

    private func item(_ name: String, provider: ProviderKind = .github) -> WatchedItem {
        WatchedItem(provider: provider, id: name, displayName: name)
    }

    private func report(_ name: String, _ status: RunStatus,
                        error: String? = nil) -> ItemReport {
        if let error { return ItemReport(item: item(name), error: error) }
        return ItemReport(item: item(name), run: RunInfo(status: status))
    }

    func testNotifiesWhenItemTransitionsToFailure() {
        let pending = NotificationService.pendingNotifications(
            previous: ["github:a": .success],
            current: [report("a", .failure)])
        XCTAssertEqual(pending.count, 1)
        XCTAssertEqual(pending.first?.title, "a failed")
    }

    func testDoesNotRepeatWhileStillFailing() {
        let pending = NotificationService.pendingNotifications(
            previous: ["github:a": .failure],
            current: [report("a", .failure)])
        XCTAssertTrue(pending.isEmpty,
                      "a persistent failure must not re-notify every poll")
    }

    func testNotifiesOnFirstSeenFailure() {
        // Item had no previous state — still worth a notification.
        let pending = NotificationService.pendingNotifications(
            previous: [:],
            current: [report("a", .failure)])
        XCTAssertEqual(pending.count, 1)
    }

    func testSilentForSuccessRunningAndRecovery() {
        let pending = NotificationService.pendingNotifications(
            previous: ["github:a": .failure, "github:b": .failure],
            current: [report("a", .success), report("b", .running), report("c", .success)])
        XCTAssertTrue(pending.isEmpty)
    }

    func testProviderErrorReportCountsAsFailure() {
        let pending = NotificationService.pendingNotifications(
            previous: ["github:a": .success],
            current: [report("a", .neutral, error: "401")])
        XCTAssertEqual(pending.count, 1, "effectiveStatus maps errors to failure")
        XCTAssertEqual(pending.first?.body, "401")
    }

    func testBodyFallsBackToWorkflowAndBranch() {
        var r = ItemReport(item: item("a"),
                           run: RunInfo(status: .failure, workflow: "ci", branch: "main"))
        XCTAssertEqual(
            NotificationService.pendingNotifications(previous: [:], current: [r]).first?.body,
            "ci · main")
        r.run?.workflow = nil
        r.run?.branch = nil
        XCTAssertEqual(
            NotificationService.pendingNotifications(previous: [:], current: [r]).first?.body,
            "GitHub Actions")
    }

    func testAppleScriptQuoting() {
        XCTAssertEqual("plain".appleScriptQuoted, "\"plain\"")
        XCTAssertEqual("a\"b".appleScriptQuoted, "\"a\\\"b\"")
        XCTAssertEqual("a\\b".appleScriptQuoted, "\"a\\\\b\"")
        XCTAssertEqual("a\nb".appleScriptQuoted, "\"a b\"")
    }
}
