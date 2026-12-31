import SwiftUI

// MARK: - NavTabButton (extracted for @State hover)

struct NavTabButton: View {
    let label: String
    let icon: String?
    let isActive: Bool
    let isDropTargeted: Bool
    let colorScheme: ColorScheme
    let action: () -> Void

    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 5) {
                if let icon {
                    Image(systemName: icon)
                        .font(.system(size: 11, weight: .medium))
                }

                Text(label)
                    .font(isActive ? DesignTokens.Nav.activeFont : DesignTokens.Nav.inactiveFont)
                    .lineLimit(1)
            }
            .foregroundStyle(
                isActive
                    ? DesignTokens.Nav.activeTextColor(for: colorScheme)
                    : DesignTokens.Nav.inactiveTextColor(for: colorScheme)
            )
            .padding(.horizontal, 10)
            .frame(height: DesignTokens.Nav.tabHeight)
            .background(
                isDropTargeted
                    ? Color.accentColor.opacity(colorScheme == .dark ? 0.24 : 0.16)
                    : isActive || isHovered
                    ? DesignTokens.Nav.activeBackground(for: colorScheme)
                    : Color.clear
            )
            .overlay(
                RoundedRectangle(cornerRadius: DesignTokens.Nav.tabCornerRadius, style: .continuous)
                    .strokeBorder(
                        isDropTargeted ? Color.accentColor.opacity(0.7) : Color.clear,
                        lineWidth: 1
                    )
            )
            .clipShape(RoundedRectangle(cornerRadius: DesignTokens.Nav.tabCornerRadius, style: .continuous))
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .animation(.easeInOut(duration: 0.15), value: isHovered)
        .animation(.easeInOut(duration: 0.15), value: isActive)
        .animation(.easeInOut(duration: 0.12), value: isDropTargeted)
    }
}

// MARK: - NavIconButton (icon-only button with hover)

struct NavIconButton: View {
    let icon: String
    let iconSize: CGFloat
    let colorScheme: ColorScheme
    let action: () -> Void

    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: iconSize, weight: .medium))
                .foregroundStyle(DesignTokens.Nav.inactiveTextColor(for: colorScheme))
                .frame(width: 28, height: DesignTokens.Nav.tabHeight)
                .background(
                    isHovered
                        ? DesignTokens.Nav.activeBackground(for: colorScheme)
                        : Color.clear
                )
                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .animation(.easeInOut(duration: 0.15), value: isHovered)
    }
}
