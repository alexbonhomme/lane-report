import XCTest

final class ConfigStoreTests: XCTestCase {
    private var savedURL: URL!
    private var tmpDir: URL!

    override func setUp() {
        super.setUp()
        savedURL = ConfigStore.fileURL
        tmpDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("lanereport-tests-\(UUID().uuidString)")
        ConfigStore.fileURL = tmpDir
            .appendingPathComponent("sub").appendingPathComponent("config.json")
    }

    override func tearDown() {
        ConfigStore.fileURL = savedURL
        try? FileManager.default.removeItem(at: tmpDir)
        super.tearDown()
    }

    func testLoadMissingFileReturnsDefaults() {
        let cfg = ConfigStore.load()
        XCTAssertFalse(cfg.github.enabled)
        XCTAssertFalse(cfg.forgejo.enabled)
        XCTAssertFalse(cfg.cloudflare.enabled)
        XCTAssertTrue(cfg.watched.isEmpty)
        XCTAssertEqual(cfg.pollInterval, 60)
        XCTAssertTrue(cfg.notificationsEnabled)
    }

    func testSaveLoadRoundTrip() {
        var cfg = AppConfig()
        cfg.github.enabled = true
        cfg.forgejo.enabled = true
        cfg.forgejo.baseURL = "https://git.example.com"
        cfg.cloudflare.accountID = "abc123"
        cfg.pollInterval = 120
        cfg.notificationsEnabled = false
        cfg.watched = [
            WatchedItem(provider: .github, id: "o/r", displayName: "o/r"),
            WatchedItem(provider: .cloudflare, id: "worker", tag: "t1", displayName: "worker"),
        ]
        ConfigStore.save(cfg)

        let loaded = ConfigStore.load()
        XCTAssertTrue(loaded.github.enabled)
        XCTAssertTrue(loaded.forgejo.enabled)
        XCTAssertEqual(loaded.forgejo.baseURL, "https://git.example.com")
        XCTAssertEqual(loaded.cloudflare.accountID, "abc123")
        XCTAssertEqual(loaded.pollInterval, 120)
        XCTAssertFalse(loaded.notificationsEnabled)
        XCTAssertEqual(loaded.watched.count, 2)
        XCTAssertEqual(loaded.watched.first?.key, "github:o/r")
        XCTAssertEqual(loaded.watched.last?.tag, "t1")
    }

    func testSaveCreatesParentDirectory() {
        // fileURL points into a nonexistent subdirectory — save must
        // create it rather than silently dropping the config.
        ConfigStore.save(AppConfig())
        XCTAssertTrue(FileManager.default.fileExists(atPath: ConfigStore.fileURL.path))
    }

    func testCorruptFileFallsBackToDefaults() throws {
        try FileManager.default.createDirectory(
            at: ConfigStore.fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("not json {{{".utf8).write(to: ConfigStore.fileURL)
        let cfg = ConfigStore.load()
        XCTAssertTrue(cfg.watched.isEmpty)
        XCTAssertEqual(cfg.pollInterval, 60)
    }
}
