import AppKit

/// Owns the panel's NSEvent monitors so they are always installed and removed as a set.
@MainActor
final class PanelEventMonitors {
    private var tokens: [Any] = []

    /// - Parameters:
    ///   - onMouseOutsideApp: Mouse events delivered to other apps.
    ///   - onMouseInApp: Mouse events delivered to this app, before views see them.
    ///   - onKeyDown: Returns true when the key was handled and must not reach the views.
    func start(
        onMouseOutsideApp: @escaping @MainActor (NSEvent.EventType) -> Void,
        onMouseInApp: @escaping @MainActor (NSEvent) -> Void,
        onKeyDown: @escaping @MainActor (NSEvent) -> Bool
    ) {
        stop()
        let mouseEvents: NSEvent.EventTypeMask = [.leftMouseDown, .rightMouseDown, .leftMouseUp]

        let outside = NSEvent.addGlobalMonitorForEvents(matching: mouseEvents) { event in
            let type = event.type
            Task { @MainActor in onMouseOutsideApp(type) }
        }
        let inside = NSEvent.addLocalMonitorForEvents(matching: mouseEvents) { event in
            MainActor.assumeIsolated { onMouseInApp(event) }
            return event
        }
        let keys = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            let handled = MainActor.assumeIsolated { onKeyDown(event) }
            return handled ? nil : event
        }
        tokens = [outside, inside, keys].compactMap { $0 }
    }

    func stop() {
        tokens.forEach(NSEvent.removeMonitor)
        tokens = []
    }
}
