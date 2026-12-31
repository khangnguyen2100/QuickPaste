#!/bin/bash
set -euo pipefail

# QuickPaste Release Build & DMG Creation Script

APP_NAME="QuickPaste"
SCHEME="QuickPaste"
PROJECT="QuickPaste.xcodeproj"
SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
PROJECT_DIR="$(dirname "$SCRIPT_DIR")"
BUILD_DIR="${PROJECT_DIR}/build"
ARCHIVE_PATH="${BUILD_DIR}/${APP_NAME}.xcarchive"
EXPORT_DIR="${BUILD_DIR}/export"
DMG_DIR="${BUILD_DIR}/dmg"
DMG_OUTPUT=""

export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"

# Get version from Info.plist
VERSION=$(/usr/libexec/PlistBuddy -c "Print CFBundleShortVersionString" "${PROJECT_DIR}/Source/Info.plist")
# Filename must match appcast enclosure URL (QuickPaste-v{VERSION}.dmg)
DMG_OUTPUT="${BUILD_DIR}/${APP_NAME}-v${VERSION}.dmg"

echo "==> Building ${APP_NAME} v${VERSION} (Release)"

# Clean previous build
rm -rf "${BUILD_DIR}"
mkdir -p "${BUILD_DIR}" "${EXPORT_DIR}" "${DMG_DIR}"

# Generate Xcode project
echo "==> Generating Xcode project..."
cd "${PROJECT_DIR}"
xcodegen generate

# Archive
echo "==> Archiving..."
xcodebuild archive \
    -project "${PROJECT}" \
    -scheme "${SCHEME}" \
    -configuration Release \
    -archivePath "${ARCHIVE_PATH}" \
    CODE_SIGN_IDENTITY="-" \
    CODE_SIGNING_ALLOWED=YES \
    ONLY_ACTIVE_ARCH=NO \
    | tail -5

# Extract .app from archive
echo "==> Extracting app bundle..."
APP_PATH="${ARCHIVE_PATH}/Products/Applications/${APP_NAME}.app"
if [ ! -d "${APP_PATH}" ]; then
    # Fallback: try usr/local path
    APP_PATH="${ARCHIVE_PATH}/Products/usr/local/bin/${APP_NAME}.app"
fi

if [ ! -d "${APP_PATH}" ]; then
    echo "ERROR: Could not find ${APP_NAME}.app in archive"
    echo "Archive contents:"
    find "${ARCHIVE_PATH}/Products" -name "*.app" 2>/dev/null
    exit 1
fi

cp -R "${APP_PATH}" "${DMG_DIR}/"

# Re-sign everything with ad-hoc signature (inside-out order)
# Sparkle XPC services must be re-signed so they share the same signing authority
# as the host app, otherwise XPC connection fails during updates
echo "==> Re-signing with stable designated requirement..."
BUNDLE_ID=$(/usr/libexec/PlistBuddy -c "Print CFBundleIdentifier" "${DMG_DIR}/${APP_NAME}.app/Contents/Info.plist")
SPARKLE_FW="${DMG_DIR}/${APP_NAME}.app/Contents/Frameworks/Sparkle.framework/Versions/B"

# Sign inner components first (inside-out)
for xpc in "${SPARKLE_FW}/XPCServices/"*.xpc; do
    codesign --force --sign - "$xpc"
done
codesign --force --sign - "${SPARKLE_FW}/Autoupdate"
codesign --force --sign - "${SPARKLE_FW}/Updater.app"
codesign --force --sign - "${DMG_DIR}/${APP_NAME}.app/Contents/Frameworks/Sparkle.framework"

# Sign outer app last with identifier-based designated requirement.
# No --entitlements: released builds have always run outside the sandbox, unlike dev builds. Turning the sandbox on
# would move the clipboard store into a container and break Sparkle's installer, so it needs a migration first.
codesign --force --sign - --requirements "=designated => identifier \"${BUNDLE_ID}\"" "${DMG_DIR}/${APP_NAME}.app"

# Create symlink to /Applications in DMG staging
ln -s /Applications "${DMG_DIR}/Applications"

# Create DMG
echo "==> Creating DMG..."
hdiutil create \
    -volname "${APP_NAME}" \
    -srcfolder "${DMG_DIR}" \
    -ov \
    -format UDZO \
    "${DMG_OUTPUT}"

# Verify code signing inside DMG
echo "==> Verifying code signing inside DMG..."
VERIFY_MOUNT="${BUILD_DIR}/verify_mount"
mkdir -p "${VERIFY_MOUNT}"
hdiutil attach "${DMG_OUTPUT}" -nobrowse -mountpoint "${VERIFY_MOUNT}" -quiet

VERIFY_OUTPUT=$(codesign -d -v "${VERIFY_MOUNT}/${APP_NAME}.app" 2>&1)
VERIFY_ID=$(echo "${VERIFY_OUTPUT}" | grep "^Identifier=" | head -1 | sed 's/^Identifier=//')
VERIFY_FLAGS=$(echo "${VERIFY_OUTPUT}" | grep "^CodeDirectory" || true)

# Check 1: Must have proper bundle identifier (not just binary name)
if [ "${VERIFY_ID}" != "com.khangng2100.QuickPaste" ]; then
    echo "    FATAL: DMG app has wrong identifier: '${VERIFY_ID}' (expected 'com.khangng2100.QuickPaste')"
    hdiutil detach "${VERIFY_MOUNT}" -quiet
    exit 1
fi

# Check 2: Must not be linker-signed (which means re-sign didn't apply)
if echo "${VERIFY_FLAGS}" | grep -q "linker-signed"; then
    echo "    FATAL: DMG app is only linker-signed (re-sign was not applied)"
    hdiutil detach "${VERIFY_MOUNT}" -quiet
    exit 1
fi

# Check 3: Deep verification
DEEP_OUTPUT=$(codesign -vvv --deep "${VERIFY_MOUNT}/${APP_NAME}.app" 2>&1)
if ! echo "${DEEP_OUTPUT}" | grep -q "valid on disk"; then
    echo "    FATAL: DMG app failed deep code signing verification"
    echo "    ${DEEP_OUTPUT}"
    hdiutil detach "${VERIFY_MOUNT}" -quiet
    exit 1
fi

hdiutil detach "${VERIFY_MOUNT}" -quiet
echo "    ✓ Code signing verified (id=${VERIFY_ID}, deep validation passed)"

# Calculate SHA256
SHA256=$(shasum -a 256 "${DMG_OUTPUT}" | awk '{print $1}')
DMG_SIZE=$(stat -f%z "${DMG_OUTPUT}")

echo ""
echo "==> Build complete!"
echo "    DMG: ${DMG_OUTPUT}"
echo "    SHA256: ${SHA256}"
echo "    Size: $(du -h "${DMG_OUTPUT}" | awk '{print $1}')"

# EdDSA signing with Sparkle. Anything that fails here must stop the release: without a valid signature,
# installed copies of the app reject the update.
SIGN_UPDATE="${SIGN_UPDATE:-$(find "${HOME}/Library/Developer/Xcode/DerivedData" -name sign_update -path "*/Sparkle/bin/*" -print -quit 2>/dev/null || true)}"
if [ ! -x "${SIGN_UPDATE}" ]; then
    echo "ERROR: Sparkle's sign_update was not found. Run scripts/dev-run.sh once to download Sparkle." >&2
    exit 1
fi

echo ""
echo "==> Signing DMG with EdDSA..."
if [ -n "${SPARKLE_PRIVATE_KEY:-}" ]; then
    # CI has no Keychain item, so the key comes from a repository secret, through stdin to keep it off the disk.
    SIGN_OUTPUT=$(printf '%s\n' "${SPARKLE_PRIVATE_KEY}" | "${SIGN_UPDATE}" --ed-key-file - "${DMG_OUTPUT}" 2>&1) \
        || { echo "ERROR: ${SIGN_OUTPUT}" >&2; exit 1; }
else
    SIGN_OUTPUT=$("${SIGN_UPDATE}" "${DMG_OUTPUT}" 2>&1) || { echo "ERROR: ${SIGN_OUTPUT}" >&2; exit 1; }
fi
ED_SIGNATURE=$(echo "${SIGN_OUTPUT}" | sed -n 's/.*sparkle:edSignature="\([^"]*\)".*/\1/p')
if [ -z "${ED_SIGNATURE}" ]; then
    echo "ERROR: Could not read the EdDSA signature from: ${SIGN_OUTPUT}" >&2
    exit 1
fi

# Installed copies check updates against the public key they shipped with, so a signature by any other key is useless.
PUBLIC_KEY=$(/usr/libexec/PlistBuddy -c "Print SUPublicEDKey" "${PROJECT_DIR}/Source/Info.plist")
xcrun swift "${SCRIPT_DIR}/verify-signature.swift" "${DMG_OUTPUT}" "${ED_SIGNATURE}" "${PUBLIC_KEY}"

echo "==> Updating appcast.xml (first item) and the Homebrew cask..."
python3 - "${PROJECT_DIR}" "${VERSION}" "${ED_SIGNATURE}" "${DMG_SIZE}" "${SHA256}" <<'PY'
import pathlib, re, sys

root, version, signature, size, sha256 = sys.argv[1:]

def update(path, replacements):
    file = pathlib.Path(root, path)
    text = file.read_text()
    for pattern, value in replacements:
        text, count = re.subn(pattern, lambda _: value, text, count=1)
        if count != 1:
            sys.exit(f"ERROR: {path} has nothing matching {pattern}")
    file.write_text(text)

appcast = pathlib.Path(root, "appcast.xml").read_text()
first = re.search(r"<sparkle:shortVersionString>([^<]*)<", appcast)
if not first or first.group(1) != version:
    sys.exit(f"ERROR: the first appcast item is not {version}. Add it before building.")

update("appcast.xml", [
    (r'sparkle:edSignature="[^"]*"', f'sparkle:edSignature="{signature}"'),
    (r'\blength="[^"]*"', f'length="{size}"'),
])
update("Casks/quickpaste.rb", [
    (r'version "[^"]*"', f'version "{version}"'),
    (r'sha256 "[^"]*"', f'sha256 "{sha256}"'),
])
PY

echo ""
echo "==> Ready. Publish with: bash scripts/release.sh publish"
