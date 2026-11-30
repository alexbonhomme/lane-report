import XCTest

final class SecretsStoreTests: XCTestCase {
    private var savedURL: URL!
    private var tmpDir: URL!

    override func setUp() {
        super.setUp()
        savedURL = SecretsStore.fileURL
        tmpDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("lanereport-tests-\(UUID().uuidString)")
        SecretsStore.fileURL = tmpDir.appendingPathComponent("secrets.json")
    }

    override func tearDown() {
        SecretsStore.fileURL = savedURL
        try? FileManager.default.removeItem(at: tmpDir)
        super.tearDown()
    }

    func testReadMissingFileReturnsNil() {
        XCTAssertNil(SecretsStore.read(.github))
    }

    func testSaveReadDeleteRoundTrip() {
        SecretsStore.save(.github, "tok-123")
        XCTAssertEqual(SecretsStore.read(.github), "tok-123")
        XCTAssertNil(SecretsStore.read(.forgejo), "other accounts must stay empty")
        SecretsStore.delete(.github)
        XCTAssertNil(SecretsStore.read(.github))
    }

    func testSaveOverwritesExistingValue() {
        SecretsStore.save(.github, "first")
        SecretsStore.save(.github, "second")
        XCTAssertEqual(SecretsStore.read(.github), "second")
    }

    func testSaveEmptyStringDeletes() {
        SecretsStore.save(.forgejo, "x")
        SecretsStore.save(.forgejo, "")
        XCTAssertNil(SecretsStore.read(.forgejo))
    }

    func testAccountsAreIndependent() {
        SecretsStore.save(.github, "g")
        SecretsStore.save(.forgejo, "f")
        SecretsStore.delete(.github)
        XCTAssertEqual(SecretsStore.read(.forgejo), "f")
    }

    func testValuePersistsAcrossReads() {
        // load() decodes the file on every call — a fresh read must see
        // what a previous write committed (i.e. no in-memory only state).
        SecretsStore.save(.cloudflare, "cf-token")
        XCTAssertEqual(SecretsStore.read(.cloudflare), "cf-token")
    }

    func testFileIsWrittenWith0600Permissions() throws {
        SecretsStore.save(.github, "t")
        let attrs = try FileManager.default.attributesOfItem(
            atPath: SecretsStore.fileURL.path)
        XCTAssertEqual(attrs[.posixPermissions] as? Int, 0o600)
    }

    func testLoosePermissionsAreRepairedOnRead() throws {
        try FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)
        try Data("{\"github\":\"x\"}".utf8).write(to: SecretsStore.fileURL)
        try FileManager.default.setAttributes(
            [.posixPermissions: 0o644], ofItemAtPath: SecretsStore.fileURL.path)

        XCTAssertEqual(SecretsStore.read(.github), "x")
        let attrs = try FileManager.default.attributesOfItem(
            atPath: SecretsStore.fileURL.path)
        XCTAssertEqual(attrs[.posixPermissions] as? Int, 0o600,
                       "a permissive secrets file must be tightened back to 600")
    }
}
