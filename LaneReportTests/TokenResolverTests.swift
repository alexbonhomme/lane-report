import XCTest

/// Mutable cell so @Sendable source closures can record calls.
private final class Counter: @unchecked Sendable {
    var value = 0
    func bump() -> String { value += 1; return "t" }
}

final class TokenResolverTests: XCTestCase {
    private var savedURL: URL!
    private var tmpDir: URL!
    private var resolver: AppState.TokenResolver!

    override func setUp() {
        super.setUp()
        savedURL = SecretsStore.fileURL
        tmpDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("lanereport-tests-\(UUID().uuidString)")
        SecretsStore.fileURL = tmpDir.appendingPathComponent("secrets.json")
        resolver = AppState.TokenResolver()
    }

    override func tearDown() {
        SecretsStore.fileURL = savedURL
        resolver = nil
        try? FileManager.default.removeItem(at: tmpDir)
        super.tearDown()
    }

    func testPrefersStoredTokenOverSource() {
        SecretsStore.save(.github, "stored")
        let calls = Counter()
        let t = resolver.token(.github, source: { calls.bump() })
        XCTAssertEqual(t, "stored")
        XCTAssertEqual(calls.value, 0, "stored token must win — source is a fallback")
    }

    func testFallsBackToSourceAndPersistsIt() {
        let t = resolver.token(.github, source: { "cli-token" })
        XCTAssertEqual(t, "cli-token")
        XCTAssertEqual(SecretsStore.read(.github), "cli-token",
                       "a discovered token is persisted so the source runs once")
    }

    func testCachesResolution() {
        let calls = Counter()
        _ = resolver.token(.forgejo, source: { calls.bump() })
        _ = resolver.token(.forgejo, source: { calls.bump() })
        XCTAssertEqual(calls.value, 1, "second call must hit the in-memory cache")
    }

    func testReturnsNilWhenNothingResolves() {
        XCTAssertNil(resolver.token(.cloudflare, source: { nil }))
        XCTAssertNil(SecretsStore.read(.cloudflare),
                     "a nil resolution must not write anything")
    }

    func testSaveWritesStoreAndCache() {
        resolver.save(.github, "manual")
        XCTAssertEqual(SecretsStore.read(.github), "manual")
        XCTAssertTrue(resolver.has(.github))
    }

    func testSaveEmptyDeletes() {
        resolver.save(.github, "manual")
        resolver.save(.github, "")
        XCTAssertNil(SecretsStore.read(.github))
        XCTAssertFalse(resolver.has(.github))
    }

    func testHasReflectsStoreContents() {
        XCTAssertFalse(resolver.has(.forgejo))
        SecretsStore.save(.forgejo, "t")
        XCTAssertTrue(resolver.has(.forgejo))
    }
}
