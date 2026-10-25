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

Do **not** use `scripts/build-release.sh` for day-to-day development — that script archives a Release build, signs Sparkle inside-out, builds a DMG, and updates `appcast.xml`.

## Release & Distribution

Release host: [GitHub](https://github.com/khangnguyen2100/QuickPaste). DMG filename: `QuickPaste-v{VERSION}.dmg` (matches appcast URL). Releases are built locally (Sparkle EdDSA key lives in the Keychain), not in CI.

### Checklist (each release)

1. **Bump version** in `Source/Info.plist`:
   - `CFBundleShortVersionString` — user-facing, e.g. `1.0.2`
   - `CFBundleVersion` — integer build number Sparkle compares, e.g. `2` (must increase every release)
2. **Add a new `<item>` at the top of `appcast.xml`** (copy the previous block). Fill:
   - `title`, `sparkle:version` (= `CFBundleVersion`), `sparkle:shortVersionString`, release notes, `pubDate`
   - enclosure `url`: `https://github.com/khangnguyen2100/QuickPaste/releases/download/v{VERSION}/QuickPaste-v{VERSION}.dmg`
   - leave `sparkle:edSignature` / `length` as placeholders — the build script fills the **first** item only
3. **Build**: `bash scripts/build-release.sh`
   - Writes `build/QuickPaste-v{VERSION}.dmg`
   - EdDSA-signs the DMG and patches `edSignature` + `length` on the first appcast item
4. **Sanity-check `appcast.xml`**: first item has real signature/length; older items unchanged
5. **Commit & push** code + `Info.plist` + `appcast.xml`
6. **Tag**: `git tag v{VERSION} && git push origin v{VERSION}`
7. **Create GitHub release**: `gh release create v{VERSION} build/QuickPaste-v{VERSION}.dmg --repo khangnguyen2100/QuickPaste --title v{VERSION}` (or web UI) — upload **only** the DMG
8. On Gatekeeper issues: `xattr -cr /Applications/QuickPaste.app`

**Important:** Add the new appcast item **before** running the build script. The script does not create items — it only overwrites signature/length of the first `<item>`.

## Sparkle Auto-Update

- Uses the Sparkle 2.x SPM dependency for in-app auto-updates
- appcast URL: `https://raw.githubusercontent.com/khangnguyen2100/QuickPaste/main/appcast.xml`
- The EdDSA private key is stored in the macOS Keychain (`sign_update` accesses it automatically)
- The public key is set in Info.plist `SUPublicEDKey` (safe to expose)
- `CheckForUpdatesViewModel` (`Services/UpdaterService.swift`): passed to views via `@EnvironmentObject`
- **Code signing (very important)**: the build script uses ad-hoc signing + an identifier-based designated requirement re-sign. **You must sign in inside-out order**: Sparkle's internal XPC services (Installer.xpc, Downloader.xpc) → Autoupdate, Updater.app → Sparkle.framework → the outer app bundle. If you only re-sign the outer app and skip the internal XPC, Sparkle hits a signature chain mismatch when launching the installer, causing the "An error occurred while launching the installer" error

## Project Rules

- Swift 6 strict concurrency (`SWIFT_STRICT_CONCURRENCY: complete`)
- macOS 14+ target
- Uses SwiftData (`#Index` and `#Unique` are macOS 15-only, so do not use them)
- KeyboardShortcuts, Sparkle SPM dependencies
- `skipNextChange` pattern: ClipboardMonitor.skipNextChange() is required before calling PasteService
- Hosts SwiftUI via NSPanel(nonactivatingPanel) + NSHostingView
- **SwiftData save rule**: always call `try? modelContext.save()` after data changes (insert/delete/update). Do not rely on autosave
- **View lifecycle caution**: conditionally showing a view containing `@Query` with if/else inside an NSHostingView can break @Query synchronization on destroy/recreate. Use the ZStack + opacity pattern
