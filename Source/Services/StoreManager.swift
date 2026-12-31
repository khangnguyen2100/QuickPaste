import Foundation
import os.log
import SQLite3
import SwiftData

/// Locates, backs up and opens the SwiftData store.
enum StoreManager {

    static let logger = Logger(subsystem: "com.khangng2100.QuickPaste", category: "StoreManager")

    private static let storeDirectoryName = "com.khangng2100.QuickPaste"
    private static let storeFileName = "QuickPaste.store"
    private static let legacyStoreFileName = "default.store"
    // SwiftData external storage: .{storeName_without_ext}_SUPPORT/_EXTERNAL_DATA/
    private static let supportDirName = ".QuickPaste_SUPPORT"
    private static let legacySupportDirName = ".default_SUPPORT"
    private static let sqliteSuffixes = ["", "-wal", "-shm"]

    // MARK: - Opening

    static func makeContainer() -> ModelContainer {
        let schema = Schema([ClipboardItem.self, Pinboard.self, PinboardEntry.self, ExcludedApp.self])
        let storeURL = resolveStoreURL()

        func open(_ configuration: ModelConfiguration) throws -> ModelContainer {
            try ModelContainer(for: schema, configurations: [configuration])
        }

        stageBackup(at: storeURL)
        do {
            let container = try open(ModelConfiguration(url: storeURL))
            commitBackup(at: storeURL)
            return container
        } catch {
            logger.error("Failed to open store: \(error.localizedDescription)")
            discardStagedBackup(at: storeURL)
        }

        // Move the unreadable store aside and start fresh.
        if quarantineStore(at: storeURL) {
            do {
                return try open(ModelConfiguration(url: storeURL))
            } catch {
                logger.error("Recovery failed: \(error.localizedDescription)")
            }
        }

        // Last resort: the app works, but nothing is saved.
        do {
            return try open(ModelConfiguration(isStoredInMemoryOnly: true))
        } catch {
            fatalError("Cannot create any ModelContainer: \(error)")
        }
    }

    // MARK: - Location

    /// Returns the store URL, moving a pre-1.0 default.store into place if there is one.
    static func resolveStoreURL(
        in appSupport: URL = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
    ) -> URL {
        let fm = FileManager.default
        let directory = appSupport.appendingPathComponent(storeDirectoryName, isDirectory: true)
        try? fm.createDirectory(at: directory, withIntermediateDirectories: true)
        // Clipboard history is private: keep it unreadable to other users of this Mac.
        try? fm.setAttributes([.posixPermissions: 0o700], ofItemAtPath: directory.path)

        let storeURL = directory.appendingPathComponent(storeFileName)
        let legacyURL = appSupport.appendingPathComponent(legacyStoreFileName)
        if !fm.fileExists(atPath: storeURL.path), isQuickPasteStore(legacyURL) {
            migrateStore(from: legacyURL, to: storeURL)
        }
        return storeURL
    }

    /// default.store is SwiftData's default name, so outside the sandbox it may belong to a different app.
    private static func isQuickPasteStore(_ url: URL) -> Bool {
        guard FileManager.default.fileExists(atPath: url.path) else { return false }
        var database: OpaquePointer?
        defer { sqlite3_close(database) }
        guard sqlite3_open_v2(url.path, &database, SQLITE_OPEN_READONLY, nil) == SQLITE_OK else { return false }

        var statement: OpaquePointer?
        defer { sqlite3_finalize(statement) }
        let query = "SELECT 1 FROM sqlite_master WHERE type = 'table' AND name = 'ZCLIPBOARDITEM'"
        guard sqlite3_prepare_v2(database, query, -1, &statement, nil) == SQLITE_OK else { return false }
        return sqlite3_step(statement) == SQLITE_ROW
    }

    private static func migrateStore(from source: URL, to destination: URL) {
        let fm = FileManager.default
        let sourceDir = source.deletingLastPathComponent()
        let destinationDir = destination.deletingLastPathComponent()

        var moves = sqliteSuffixes.map {
            (sourceDir.appendingPathComponent(source.lastPathComponent + $0),
             destinationDir.appendingPathComponent(destination.lastPathComponent + $0))
        }
        moves.append((sourceDir.appendingPathComponent(legacySupportDirName),
                      destinationDir.appendingPathComponent(supportDirName)))

        for (from, to) in moves where fm.fileExists(atPath: from.path) {
            do {
                try fm.moveItem(at: from, to: to)
            } catch {
                logger.error("Failed to move \(from.lastPathComponent): \(error.localizedDescription)")
                if from == source { return }
            }
        }
        logger.info("Migrated legacy store")
    }

    // MARK: - Backup

    // The copy is staged before opening the store and only replaces the previous backup once the store has opened,
    // so a corrupted store never overwrites the last good backup.

    static func stageBackup(at storeURL: URL) {
        discardStagedBackup(at: storeURL)
        copyStore(storeURL, tag: ".backup-staged")
    }

    static func commitBackup(at storeURL: URL) {
        let fm = FileManager.default
        // Nothing staged (first launch, or the copy failed): keep the backup we have.
        guard fm.fileExists(atPath: taggedFiles(storeURL, ".backup-staged")[0].path) else { return }
        for (staged, backup) in zip(taggedFiles(storeURL, ".backup-staged"), taggedFiles(storeURL, ".backup")) {
            // Also remove files with no staged counterpart: an old WAL must not be paired with a new store.
            try? fm.removeItem(at: backup)
            try? fm.moveItem(at: staged, to: backup)
        }
    }

    static func discardStagedBackup(at storeURL: URL) {
        taggedFiles(storeURL, ".backup-staged").forEach { try? FileManager.default.removeItem(at: $0) }
    }

    private static func copyStore(_ storeURL: URL, tag: String) {
        for (source, copy) in zip(taggedFiles(storeURL, ""), taggedFiles(storeURL, tag)) {
            try? FileManager.default.copyItem(at: source, to: copy)
        }
    }

    /// The main file, WAL, SHM and external storage directory, with `tag` added to each name. Always the same order.
    private static func taggedFiles(_ storeURL: URL, _ tag: String) -> [URL] {
        let directory = storeURL.deletingLastPathComponent()
        return sqliteSuffixes.map { directory.appendingPathComponent(storeURL.lastPathComponent + tag + $0) }
            + [directory.appendingPathComponent(supportDirName + tag)]
    }

    // MARK: - Recovery

    /// Moves an unreadable store and its related files aside so they can be recovered manually.
    /// Returns false, moving nothing, if the main file can't be moved, so it never gets split from its WAL.
    @discardableResult
    static func quarantineStore(at storeURL: URL) -> Bool {
        let fm = FileManager.default
        let tag = ".corrupt-\(Int(Date().timeIntervalSince1970))"
        for (source, destination) in zip(taggedFiles(storeURL, ""), taggedFiles(storeURL, tag))
        where fm.fileExists(atPath: source.path) {
            do {
                try fm.moveItem(at: source, to: destination)
            } catch {
                logger.error("Failed to quarantine \(source.lastPathComponent): \(error.localizedDescription)")
                if source.lastPathComponent == storeURL.lastPathComponent { return false }
            }
        }
        return true
    }
}
