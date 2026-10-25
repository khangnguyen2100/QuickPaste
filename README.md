# QuickPaste

A simple clipboard manager for macOS.

## Demo

![QuickPaste](assets/image.png)

<video src="assets/demo.mp4" controls width="720"></video>

[`assets/demo.mp4`](demo.mp4)

## Features

- Clipboard history with a floating panel (default shortcut: ⌘⇧V)
- Supports text, rich text, images, links, files, and colors
- Pinboards for saving important clips
- Search and filter history
- Exclude apps from clipboard capture
- Customizable keyboard shortcuts
- Launch at login
- In-app updates via Sparkle

## Release and installation

Download the latest DMG from the [Releases](https://github.com/khangnguyen2100/QuickPaste/releases) page.

Open the DMG, drag QuickPaste to Applications, then launch it.

If macOS blocks the app (Gatekeeper):

```bash
xattr -cr /Applications/QuickPaste.app
```

## Usage

1. Grant Accessibility permission when prompted (needed to paste into other apps).
2. Press **⌘⇧V** to open the history panel.
3. Click an item (or use arrow keys + Return) to paste it.
4. Use pinboards to keep clips you want to keep around.
5. Open Settings from the menu bar icon to change history limit, shortcuts, appearance, and exclusions.

Default clear-history shortcut: **⌘⇧⌫**.

## Tech Stack

- Swift 6 / SwiftUI
- SwiftData
- macOS 14+
- [KeyboardShortcuts](https://github.com/sindresorhus/KeyboardShortcuts)
- [Sparkle](https://github.com/sparkle-project/Sparkle)

## License

[MIT](LICENSE)
