cask "quickpaste" do
  version "1.1.1"
  sha256 "c7a010a11d6f7bd8208b64a0c228139588d12b0b4ee4849d6442fa3487e6bfa2"

  url "https://github.com/khangnguyen2100/QuickPaste/releases/download/v#{version}/QuickPaste-v#{version}.dmg"
  name "QuickPaste"
  desc "Clipboard manager with history, search and pinboards"
  homepage "https://github.com/khangnguyen2100/QuickPaste"

  livecheck do
    url "https://raw.githubusercontent.com/khangnguyen2100/QuickPaste/main/appcast.xml"
    strategy :sparkle, &:short_version
  end

  auto_updates true
  depends_on macos: :sonoma

  app "QuickPaste.app"

  # The app is not notarized, so Gatekeeper would refuse to open it. The download was already checked against sha256.
  postflight_steps do
    run "/usr/bin/xattr", args: ["-dr", "com.apple.quarantine", "{{appdir}}/QuickPaste.app"]
  end

  uninstall quit: "com.khangng2100.QuickPaste"

  zap trash: [
    "~/Library/Application Support/com.khangng2100.QuickPaste",
    "~/Library/Caches/com.khangng2100.QuickPaste",
    "~/Library/Containers/com.khangng2100.QuickPaste",
    "~/Library/HTTPStorages/com.khangng2100.QuickPaste",
    "~/Library/Preferences/com.khangng2100.QuickPaste.plist",
  ]

  caveats <<~EOS
    QuickPaste is not notarized by Apple. This cask removes the quarantine flag so macOS will open it.

    To paste into other apps, allow QuickPaste in
    System Settings > Privacy & Security > Accessibility.
  EOS
end
