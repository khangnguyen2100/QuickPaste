import SwiftUI

/// The horizontal, keyboard-navigable row of cards shared by History and pinboards.
struct CardStrip<Element: Identifiable, Card: View>: View {
    let elements: [Element]
    let selectedIndex: Int?
    var showsIndicators = false
    @ViewBuilder let card: (_ index: Int, _ element: Element, _ size: CGSize) -> Card

    var body: some View {
        GeometryReader { geometry in
            let size = Self.cardSize(forHeight: geometry.size.height)

            ScrollViewReader { proxy in
                ScrollView(.horizontal, showsIndicators: showsIndicators) {
                    LazyHGrid(rows: [GridItem(.fixed(size.height), spacing: 10)], spacing: 8) {
                        ForEach(Array(elements.enumerated()), id: \.element.id) { index, element in
                            card(index, element, size)
                                .id(element.id)
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 9)
                }
                .onChange(of: selectedIndex) { _, index in
                    guard let index, elements.indices.contains(index) else { return }
                    withAnimation(.easeOut(duration: 0.15)) {
                        proxy.scrollTo(elements[index].id, anchor: .center)
                    }
                }
            }
        }
    }

    private static func cardSize(forHeight available: CGFloat) -> CGSize {
        let height = min(max(available - 26, 164), 188)
        return CGSize(width: min(max(height * 1.16, 206), 228), height: height)
    }
}

struct PanelEmptyState: View {
    let title: String
    let systemImage: String
    let message: String

    static let noResults = PanelEmptyState(
        title: "No Results",
        systemImage: "magnifyingglass",
        message: "Try a different search or filter"
    )

    var body: some View {
        VStack(spacing: 10) {
            Image(systemName: systemImage)
                .font(.system(size: 30, weight: .regular))
                .foregroundStyle(.tertiary)

            VStack(spacing: 4) {
                Text(title)
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(.primary.opacity(0.78))

                Text(message)
                    .font(.system(size: 13, weight: .regular))
                    .foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
