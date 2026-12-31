import Foundation
import SwiftData

/// Reads a clip's raw data in the background through a throwaway context.
///
/// Reading `rawData` on a main-context model keeps the whole blob in memory for as long as the model is alive,
/// which for history items is until the app quits.
@MainActor
enum ClipDataLoader {
    private static var byteCounts: [UUID: Int] = [:]

    static func data(for item: ClipboardItem) async -> Data? {
        guard let container = item.modelContext?.container else { return nil }
        let id = item.id
        return await Task.detached(priority: .userInitiated) { read(id, in: container) }.value
    }

    static func byteCount(for item: ClipboardItem) async -> Int? {
        if let cached = byteCounts[item.id] { return cached }
        guard let container = item.modelContext?.container else { return nil }
        let id = item.id
        let count = await Task.detached(priority: .utility) { read(id, in: container)?.count }.value
        byteCounts[id] = count
        return count
    }

    private nonisolated static func read(_ id: UUID, in container: ModelContainer) -> Data? {
        var descriptor = FetchDescriptor<ClipboardItem>(predicate: #Predicate { $0.id == id })
        descriptor.fetchLimit = 1
        return try? ModelContext(container).fetch(descriptor).first?.rawData
    }
}
