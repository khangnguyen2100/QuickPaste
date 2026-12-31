import Foundation

/// PNG files handed to other apps when an image clip is pasted or dragged.
struct TemporaryImageStore: Sendable {
    static let shared = TemporaryImageStore(
        directory: FileManager.default.temporaryDirectory.appendingPathComponent("QuickPaste", isDirectory: true)
    )

    let directory: URL

    func write(_ pngData: Data, sourceApp: String?, date: Date = Date()) -> URL? {
        let url = directory.appendingPathComponent(Self.filename(sourceApp: sourceApp, date: date))
        do {
            try FileManager.default.createDirectory(
                at: directory, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700]
            )
            try pngData.write(to: url)
            return url
        } catch {
            return nil
        }
    }

    /// Clipboard images can be sensitive, so files are only kept long enough for the receiving app to read them.
    func removeFiles(olderThan cutoff: Date) {
        let fm = FileManager.default
        let files = (try? fm.contentsOfDirectory(at: directory, includingPropertiesForKeys: [.contentModificationDateKey])) ?? []
        for file in files {
            guard let modified = try? file.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate,
                  modified < cutoff else { continue }
            try? fm.removeItem(at: file)
        }
    }

    /// The random suffix keeps two images copied in the same second from overwriting each other.
    static func filename(sourceApp: String?, date: Date) -> String {
        let allowed = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789 -_")
        var safeName = String(String.UnicodeScalarView((sourceApp ?? "").unicodeScalars.filter(allowed.contains)))
            .trimmingCharacters(in: .whitespaces)
        if safeName.isEmpty { safeName = "QuickPaste" }

        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd HH.mm.ss"
        return "\(safeName) \(formatter.string(from: date)) \(UUID().uuidString.prefix(8)).png"
    }
}
