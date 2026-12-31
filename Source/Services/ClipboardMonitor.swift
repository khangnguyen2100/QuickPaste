import AppKit
import SwiftData

@MainActor
@Observable
final class ClipboardMonitor {
    private(set) var isMonitoring = false

    @ObservationIgnored private var timer: Timer?
    @ObservationIgnored private var lastChangeCount = 0
    @ObservationIgnored private var modelContext: ModelContext?
    @ObservationIgnored private var excludedBundleIds: Set<String> = []
    @ObservationIgnored private var shouldSkipNextChange = false
    @ObservationIgnored private var lastCleanupAt: Date?
    private let classifier = ContentTypeClassifier()

    private static let pollInterval: TimeInterval = 0.5
    private static let cleanupInterval: TimeInterval = 3600

    func start(modelContext: ModelContext) {
        stop()
        self.modelContext = modelContext
        lastChangeCount = NSPasteboard.general.changeCount
        // A skip requested while paused refers to a change that is already behind us.
        shouldSkipNextChange = false
        loadExcludedApps()
        cleanUp(force: true)
        isMonitoring = true

        let timer = Timer.scheduledTimer(withTimeInterval: Self.pollInterval, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.poll() }
        }
        timer.tolerance = Self.pollInterval / 5
        self.timer = timer
    }

    func stop() {
        timer?.invalidate()
        timer = nil
        isMonitoring = false
    }

    func toggle() {
        if isMonitoring {
            stop()
        } else if let modelContext {
            start(modelContext: modelContext)
        }
    }

    /// Call right before writing to the pasteboard so QuickPaste doesn't record its own paste.
    func skipNextChange() {
        shouldSkipNextChange = true
    }

    func loadExcludedApps() {
        guard let modelContext else { return }
        let apps = (try? modelContext.fetch(FetchDescriptor<ExcludedApp>())) ?? []
        excludedBundleIds = Set(apps.map(\.bundleId))
    }

    /// Removes expired history and leftover temporary images, at most once an hour unless forced.
    func cleanUp(force: Bool = false) {
        guard let modelContext else { return }
        let now = Date()
        if !force, let lastCleanupAt, now.timeIntervalSince(lastCleanupAt) < Self.cleanupInterval { return }
        lastCleanupAt = now

        let imageCutoff = now.addingTimeInterval(-Self.cleanupInterval)
        Task.detached(priority: .utility) { TemporaryImageStore.shared.removeFiles(olderThan: imageCutoff) }

        if let cutoff = HistoryRetention.current().cutoff(from: now) {
            ClipStore.purgeHistory(olderThan: cutoff, in: modelContext)
        }
    }

    private func poll() {
        let pasteboard = NSPasteboard.general
        let changeCount = pasteboard.changeCount
        guard changeCount != lastChangeCount else { return }
        lastChangeCount = changeCount

        if shouldSkipNextChange {
            shouldSkipNextChange = false
            return
        }

        let sourceApp = NSWorkspace.shared.frontmostApplication
        if let bundleId = sourceApp?.bundleIdentifier, excludedBundleIds.contains(bundleId) { return }
        guard let content = classifier.classify(pasteboard) else { return }

        let appName = sourceApp?.localizedName
        let bundleId = sourceApp?.bundleIdentifier
        let capturedAt = Date()
        Task {
            let capture = await Task.detached(priority: .userInitiated) {
                ClipCapture(content: content, sourceAppName: appName, sourceAppBundleId: bundleId, capturedAt: capturedAt)
            }.value
            guard let modelContext else { return }
            ClipStore.insert(capture, in: modelContext)
            cleanUp()
        }
    }
}
