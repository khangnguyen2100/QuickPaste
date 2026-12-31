import Combine
import Sparkle

@MainActor
final class CheckForUpdatesViewModel: ObservableObject {
    @Published private(set) var canCheckForUpdates = false

    /// Installs new versions in the background, so updating takes no clicks.
    @Published var installsUpdatesAutomatically: Bool {
        didSet { updater.automaticallyDownloadsUpdates = installsUpdatesAutomatically }
    }

    private let controller: SPUStandardUpdaterController
    private var updater: SPUUpdater { controller.updater }

    init() {
        controller = SPUStandardUpdaterController(startingUpdater: true, updaterDelegate: nil, userDriverDelegate: nil)
        installsUpdatesAutomatically = controller.updater.automaticallyDownloadsUpdates
        controller.updater.publisher(for: \.canCheckForUpdates).assign(to: &$canCheckForUpdates)
    }

    func checkForUpdates() {
        controller.checkForUpdates(nil)
    }
}
