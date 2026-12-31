import AppKit
import SwiftUI

// MARK: - OptionsMenuButton (NSMenu-based for proper centering)

struct OptionsMenuButton: View {
    let colorScheme: ColorScheme
    let searchState: SearchState

    var body: some View {
        NavIconButton(
            icon: "ellipsis",
            iconSize: 14,
            colorScheme: colorScheme
        ) {
            showMenu()
        }
    }

    private func showMenu() {
        let types = NSMenu()
        for type in ContentType.allCases {
            types.addItem(ActionMenuItem(type.displayName, isOn: searchState.selectedContentTypes.contains(type)) {
                searchState.toggleContentType(type)
            })
        }
        if !searchState.selectedContentTypes.isEmpty {
            types.addItem(.separator())
            types.addItem(ActionMenuItem("Clear Filters") { searchState.selectedContentTypes = [] })
        }

        let dates = NSMenu()
        for filter in SearchState.DateFilter.allCases {
            dates.addItem(ActionMenuItem(filter.rawValue, isOn: searchState.dateFilter == filter) {
                searchState.dateFilter = filter
            })
        }

        let menu = NSMenu()
        menu.addItem(submenu("Filter by Type", types))
        menu.addItem(submenu("Filter by Date", dates))
        menu.popUp(positioning: nil, at: NSEvent.mouseLocation, in: nil)
    }

    private func submenu(_ title: String, _ menu: NSMenu) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        item.submenu = menu
        return item
    }
}

/// A menu item that runs a closure.
@MainActor
private final class ActionMenuItem: NSMenuItem {
    private let handler: () -> Void

    init(_ title: String, isOn: Bool = false, handler: @escaping () -> Void) {
        self.handler = handler
        super.init(title: title, action: #selector(run), keyEquivalent: "")
        target = self
        state = isOn ? .on : .off
    }

    @available(*, unavailable)
    required init(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    @objc private func run() {
        handler()
    }
}
