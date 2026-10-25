import Foundation
import os.log

enum StoreManager {

    static let logger = Logger(
        subsystem: "com.khangng2100.QuickPaste",
        category: "StoreManager"
    )

    private static let storeDirectoryName = "com.khangng2100.QuickPaste"
    private static let storeFileName = "QuickPaste.store"
    private static let legacyStoreFileName = "default.store"
    // SwiftData external storage: .{storeName_without_ext}_SUPPORT/_EXTERNAL_DATA/
    private static let legacySupportDirName = ".default_SUPPORT"
    private static let newSupportDirName = ".QuickPaste_SUPPORT"

    /// Returns the canonical store URL. Automatically migrates an existing default.store if present.
    static func resolveStoreURL() -> URL {
        let fm = FileManager.default
        let appSupport = fm.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        let appDir = appSupport.appendingPathComponent(storeDirectoryName, isDirectory: true)
        try? fm.createDirectory(at: appDir, withIntermediateDirectories: true)

        let newStoreURL = appDir.appendingPathComponent(storeFileName)

        if fm.fileExists(atPath: newStoreURL.path) {
            logger.info("Using existing store at \(newStoreURL.path)")
            return newStoreURL
        }

        // Migrate from an existing default.store
        let legacyURL = appSupport.appendingPathComponent(legacyStoreFileName)
        if fm.fileExists(atPath: legacyURL.path) {
            logger.info("Found legacy store, migrating...")
            migrateStore(from: legacyURL, to: newStoreURL, fm: fm)
        } else {
            logger.info("No existing store found, creating fresh")
        }

        return newStoreURL
    }

    /// Backs up the store + WAL + SHM + external storage
    static func backupStore(at storeURL: URL) {
        let fm = FileManager.default
        let dir = storeURL.deletingLastPathComponent()
        let name = storeURL.lastPathComponent

        for suffix in ["", "-wal", "-shm"] {
            let src = dir.appendingPathComponent(name + suffix)
            let dst = dir.appendingPathComponent(name + ".backup" + suffix)
            guard fm.fileExists(atPath: src.path) else { continue }
            try? fm.removeItem(at: dst)
            try? fm.copyItem(at: src, to: dst)
        }

        let srcSupport = dir.appendingPathComponent(newSupportDirName)
        let dstSupport = dir.appendingPathComponent(newSupportDirName + ".backup")
        if fm.fileExists(atPath: srcSupport.path) {
            try? fm.removeItem(at: dstSupport)
            try? fm.copyItem(at: srcSupport, to: dstSupport)
        }

        logger.info("Backup created")
    }

    /// For corruption recovery: moves the store and all related files aside so they can be recovered manually
    /// Returns false (and moves nothing else) if the main store file couldn't be moved, so it never gets split from its WAL.
    @discardableResult
    static func quarantineStore(at storeURL: URL) -> Bool {
        let fm = FileManager.default
        let dir = storeURL.deletingLastPathComponent()
        let name = storeURL.lastPathComponent
        let stamp = Int(Date().timeIntervalSince1970)

        let storeExists = fm.fileExists(atPath: storeURL.path)
        if storeExists {
            do {
                try fm.moveItem(at: storeURL, to: dir.appendingPathComponent("\(name).corrupt-\(stamp)"))
            } catch {
                logger.error("Failed to quarantine store: \(error.localizedDescription)")
                return false
            }
        }

        for suffix in ["-wal", "-shm"] {
            let src = dir.appendingPathComponent(name + suffix)
            guard fm.fileExists(atPath: src.path) else { continue }
            try? fm.moveItem(at: src, to: dir.appendingPathComponent("\(name).corrupt-\(stamp)\(suffix)"))
        }

        let support = dir.appendingPathComponent(newSupportDirName)
        if fm.fileExists(atPath: support.path) {
            try? fm.moveItem(at: support, to: dir.appendingPathComponent("\(newSupportDirName).corrupt-\(stamp)"))
        }
        if storeExists {
            logger.info("Quarantined store at \(storeURL.path)")
        }
        return true
    }

    // MARK: - Private

    private static func migrateStore(from source: URL, to destination: URL, fm: FileManager) {
        let sourceDir = source.deletingLastPathComponent()
        let destDir = destination.deletingLastPathComponent()
        let sourceName = source.lastPathComponent
        let destName = destination.lastPathComponent

        // Move .store, -wal, -shm
        for suffix in ["", "-wal", "-shm"] {
            let src = sourceDir.appendingPathComponent(sourceName + suffix)
            let dst = destDir.appendingPathComponent(destName + suffix)
            guard fm.fileExists(atPath: src.path) else { continue }
            do {
                try fm.moveItem(at: src, to: dst)
                logger.info("Moved \(src.lastPathComponent)")
            } catch {
                logger.error("Failed to move \(src.lastPathComponent): \(error.localizedDescription)")
                if suffix.isEmpty { return } // Abort if the main store fails
            }
        }

        // Move the external storage directory
        let srcSupport = sourceDir.appendingPathComponent(legacySupportDirName)
        let dstSupport = destDir.appendingPathComponent(newSupportDirName)
        if fm.fileExists(atPath: srcSupport.path) {
            do {
                try fm.moveItem(at: srcSupport, to: dstSupport)
                logger.info("Moved external storage directory")
            } catch {
                logger.error("Failed to move external storage: \(error.localizedDescription)")
            }
        }

        // Clean up legacy backups
        for suffix in [".backup", ".backup-wal", ".backup-shm"] {
            try? fm.removeItem(at: sourceDir.appendingPathComponent(sourceName + suffix))
        }

        logger.info("Migration complete")
    }
}
