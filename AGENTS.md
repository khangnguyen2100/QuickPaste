# QuickPaste - Agent Project Setup

## Build & Run

Use the dev script (xcodegen + Debug build + relaunch):

```bash
bash scripts/dev-run.sh
```

Optional watch mode (rebuild on `Source/` / `project.yml` changes; needs `fswatch`):

```bash
bash scripts/dev-run.sh --watch
```

Run the unit tests:

```bash
bash scripts/test.sh
```

Do **not** use `scripts/build-release.sh` for day-to-day development — that script archives a Release build, signs Sparkle inside-out, builds a DMG, and updates `appcast.xml`.

## Release & Distribution

Release host: [GitHub](https://github.com/khangnguyen2100/QuickPaste). DMG filename: `QuickPaste-v{VERSION}.dmg` (matches appcast URL).

### Automatic releases

Merging to `main` publishes a new version (`.github/workflows/release.yml`) when `Source/` or `project.yml` changed since
the last released version. It runs the tests, then `release.sh prepare` and `release.sh publish --yes`. Everything still
unreleased goes out together, so a failed release is retried by the next merge or by running the workflow by hand.

`scripts/next-release.py` reads the version bump and the notes (users see them in the update window) from the merged PRs:

- Label `release:minor` or `release:major` bumps that part; without one it's the patch number
- Label `release:skip` holds the PR back until another one is released
- Notes are the bullets under a `## Release notes` heading in the PR description, or else the PR title

Labels and descriptions can still be edited after merging, before the workflow runs again.

The workflow signs with the `SPARKLE_PRIVATE_KEY` repository secret, exported from the Keychain with Sparkle's
`generate_keys -x <file>`. It pins the Xcode version (`DEVELOPER_DIR`); change it in `build.yml` too.

### Releasing by hand

Pull `main` first: the workflow pushes its release commits there.

1. `bash scripts/release.sh prepare 1.2.0 "First change" "Second change"` bumps `Info.plist` (version and build number),
   adds the appcast item, runs `build-release.sh` (DMG in `build/`), and fills in the signature, size and cask sha256.
2. Install the DMG from `build/` and check that it works. Commit any code changes; the publish step only commits the
   release files (`Info.plist`, `appcast.xml`, `Casks/quickpaste.rb`).
3. `bash scripts/release.sh publish` commits, tags, uploads the DMG, then pushes `main`. It asks before doing anything.

`main` is pushed **last** because it carries `appcast.xml` and the cask: pushing it earlier offers users an update they
can't download yet. `gh` must be logged in to an account with push access to the repository.

### Homebrew

`Casks/quickpaste.rb` makes this repository its own tap. It can't go into the official homebrew-cask, which only accepts
notarized apps (needs a paid Apple Developer ID).

## Sparkle Auto-Update

- Uses the Sparkle 2.x SPM dependency for in-app auto-updates
- appcast URL: `https://raw.githubusercontent.com/khangnguyen2100/QuickPaste/main/appcast.xml`
- The EdDSA private key is stored in the macOS Keychain (`sign_update` accesses it automatically) and in the
  `SPARKLE_PRIVATE_KEY` repository secret. `build-release.sh` checks every signature against the public key
- The public key is set in Info.plist `SUPublicEDKey` (safe to expose)
- `CheckForUpdatesViewModel` (`Services/UpdaterService.swift`): passed to views via `@EnvironmentObject`
- **Code signing (very important)**: the build script uses ad-hoc signing + an identifier-based designated requirement re-sign. **You must sign in inside-out order**: Sparkle's internal XPC services (Installer.xpc, Downloader.xpc) → Autoupdate, Updater.app → Sparkle.framework → the outer app bundle. If you only re-sign the outer app and skip the internal XPC, Sparkle hits a signature chain mismatch when launching the installer, causing the "An error occurred while launching the installer" error

## Project Rules

- Swift 6 strict concurrency (`SWIFT_STRICT_CONCURRENCY: complete`)
- macOS 14+ target
- Uses SwiftData (`#Index` and `#Unique` are macOS 15-only, so do not use them)
- KeyboardShortcuts, Sparkle SPM dependencies
- `skipNextChange` pattern: ClipboardMonitor.skipNextChange() is required before PasteService.write
- Hosts SwiftUI via NSPanel(nonactivatingPanel) + NSHostingView
- **Never move the panel's window off its screen**, not even to animate it: another display may be stacked there. Slide
  the content inside the window instead (`PanelGeometry.hiddenContentFrame`)
- **Never give the panel `.canJoinAllSpaces`**: a panel that loses a Space doesn't get it back until relaunch. Use
  `.moveToActiveSpace`
- Don't read `ClipboardItem.rawData` of images in views; it stays in memory until the app quits. Use `ClipDataLoader`
- Released builds run **outside** the sandbox and dev builds run inside it, so they use separate stores
- Tests compile the sources they need (see `project.yml`) instead of hosting the app, so they never touch real data
- **SwiftData save rule**: always call `try? modelContext.save()` after data changes (insert/delete/update). Do not rely on autosave
- **View lifecycle caution**: conditionally showing a view containing `@Query` with if/else inside an NSHostingView can break @Query synchronization on destroy/recreate. Use the ZStack + opacity pattern
