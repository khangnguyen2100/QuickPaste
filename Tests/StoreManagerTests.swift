import SQLite3
import SwiftData
import XCTest

final class StoreManagerTests: XCTestCase {

    private let fm = FileManager.default

    private func write(_ text: String, to url: URL) throws {
        try Data(text.utf8).write(to: url)
    }

    private func read(_ url: URL) -> String? {
        try? String(contentsOf: url, encoding: .utf8)
    }

    private func createDatabase(at url: URL, table: String) {
        var database: OpaquePointer?
        XCTAssertEqual(sqlite3_open(url.path, &database), SQLITE_OK)
        XCTAssertEqual(sqlite3_exec(database, "CREATE TABLE \(table) (id INTEGER)", nil, nil, nil), SQLITE_OK)
        sqlite3_close(database)
    }

    // MARK: - Location

    func testStoreDirectoryIsPrivateToTheUser() throws {
        let store = StoreManager.resolveStoreURL(in: try makeTemporaryDirectory())
        let attributes = try fm.attributesOfItem(atPath: store.deletingLastPathComponent().path)
        XCTAssertEqual((attributes[.posixPermissions] as? NSNumber)?.int16Value, 0o700)
    }

    func testOwnLegacyStoreIsMigrated() throws {
        let appSupport = try makeTemporaryDirectory()
        let legacy = appSupport.appendingPathComponent("default.store")
        createDatabase(at: legacy, table: "ZCLIPBOARDITEM")

        let store = StoreManager.resolveStoreURL(in: appSupport)

        XCTAssertTrue(fm.fileExists(atPath: store.path))
        XCTAssertFalse(fm.fileExists(atPath: legacy.path))
    }

    /// Regression: any other app's default.store was taken over, which would have lost that app's data.
    func testAnotherAppsDefaultStoreIsLeftAlone() throws {
        let appSupport = try makeTemporaryDirectory()
        let foreign = appSupport.appendingPathComponent("default.store")
        createDatabase(at: foreign, table: "ZRECIPE")

        let store = StoreManager.resolveStoreURL(in: appSupport)

        XCTAssertFalse(fm.fileExists(atPath: store.path))
        XCTAssertTrue(fm.fileExists(atPath: foreign.path))
    }

    // MARK: - Backup

    /// Regression: the backup was overwritten before opening, so a corrupted store replaced the last good copy.
    func testFailedOpenKeepsPreviousBackup() throws {
        let store = try makeTemporaryDirectory().appendingPathComponent("QuickPaste.store")
        let backup = store.deletingLastPathComponent().appendingPathComponent("QuickPaste.store.backup")
        try write("good", to: store)
        StoreManager.stageBackup(at: store)
        StoreManager.commitBackup(at: store)

        try write("corrupt", to: store)
        StoreManager.stageBackup(at: store)
        StoreManager.discardStagedBackup(at: store)

        XCTAssertEqual(read(backup), "good")
    }

    func testCommitReplacesBackupAndDropsStaleWAL() throws {
        let directory = try makeTemporaryDirectory()
        let store = directory.appendingPathComponent("QuickPaste.store")
        try write("new", to: store)
        try write("old", to: directory.appendingPathComponent("QuickPaste.store.backup"))
        try write("old wal", to: directory.appendingPathComponent("QuickPaste.store.backup-wal"))

        StoreManager.stageBackup(at: store)
        StoreManager.commitBackup(at: store)

        XCTAssertEqual(try fm.contentsOfDirectory(atPath: directory.path).sorted(), ["QuickPaste.store", "QuickPaste.store.backup"])
        XCTAssertEqual(read(directory.appendingPathComponent("QuickPaste.store.backup")), "new")
    }

    func testCommitWithNothingStagedKeepsBackup() throws {
        let directory = try makeTemporaryDirectory()
        let backup = directory.appendingPathComponent("QuickPaste.store.backup")
        try write("good", to: backup)
        StoreManager.commitBackup(at: directory.appendingPathComponent("QuickPaste.store"))
        XCTAssertEqual(read(backup), "good")
    }

    // MARK: - Recovery

    func testQuarantineMovesStoreAndWALAside() throws {
        let directory = try makeTemporaryDirectory()
        let store = directory.appendingPathComponent("QuickPaste.store")
        try write("bad", to: store)
        try write("wal", to: directory.appendingPathComponent("QuickPaste.store-wal"))

        XCTAssertTrue(StoreManager.quarantineStore(at: store))

        let names = try fm.contentsOfDirectory(atPath: directory.path)
        XCTAssertEqual(names.count, 2)
        XCTAssertTrue(names.allSatisfy { $0.contains(".corrupt-") }, "\(names)")
    }
}
