# QuickPaste

A simple clipboard manager for macOS.

## Demo

![QuickPaste](assets/image.png)

<video src="assets/demo.mp4" controls width="720"></video>

[`assets/demo.mp4`](assets/demo.mp4)

## Features

- Clipboard history with a floating panel (default shortcut: ⌘⇧V)
- Supports text, rich text, images, links, files, and colors
- Pinboards for saving important clips
- Search and filter history
- Exclude apps from clipboard capture
- Customizable keyboard shortcuts
- Launch at login
- Automatic in-app updates

## Install

With [Homebrew](https://brew.sh):

```bash
brew tap khangnguyen2100/quickpaste https://github.com/khangnguyen2100/QuickPaste
```

```bash
brew install --cask khangnguyen2100/quickpaste/quickpaste
```

Or download the latest DMG from the [Releases](https://github.com/khangnguyen2100/QuickPaste/releases) page and drag
QuickPaste to Applications. QuickPaste is not notarized by Apple, so after a manual install macOS blocks it until you run:

```bash
xattr -dr com.apple.quarantine /Applications/QuickPaste.app
```

The Homebrew install does this for you.

## Update

QuickPaste checks for updates by itself. To install them without being asked, turn on
**Settings → About → Install updates automatically**.

With Homebrew you can also update from the terminal:

```bash
brew upgrade --cask --greedy quickpaste
```

## Usage

1. Grant Accessibility permission when prompted (needed to paste into other apps).
2. Press **⌘⇧V** to open the history panel.
3. Click an item (or use arrow keys + Return) to paste it.
4. Use pinboards to keep clips you want to keep around.
5. Open Settings from the menu bar icon to change history limit, shortcuts, appearance, and exclusions.

Default clear-history shortcut, while the panel is open: **⌘⇧⌫**.

## Tech Stack

- Swift 6 / SwiftUI
- SwiftData
- macOS 14+
- [KeyboardShortcuts](https://github.com/sindresorhus/KeyboardShortcuts)
- [Sparkle](https://github.com/sparkle-project/Sparkle)

## License

[MIT](LICENSE)
