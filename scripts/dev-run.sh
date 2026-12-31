#!/bin/bash
set -euo pipefail

# QuickPaste dev rebuild & reload
# Usage:
#   bash scripts/dev-run.sh          # build once, then relaunch app
#   bash scripts/dev-run.sh --watch  # rebuild+relaunch on every source change (needs fswatch)

APP_NAME="QuickPaste"
SCHEME="QuickPaste"
PROJECT="QuickPaste.xcodeproj"
SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
PROJECT_DIR="$(dirname "$SCRIPT_DIR")"

export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"

cd "$PROJECT_DIR"

build_and_run() {
    echo "==> Generating project (xcodegen)"
    xcodegen generate

    echo "==> Building ($SCHEME, Debug)"
    xcodebuild -project "$PROJECT" -scheme "$SCHEME" -configuration Debug build

    # Resolve the built app path from build settings (no hardcoded DerivedData hash).
    local built_dir
    built_dir=$(xcodebuild -project "$PROJECT" -scheme "$SCHEME" -configuration Debug \
        -showBuildSettings 2>/dev/null \
        | awk -F' = ' '/ BUILT_PRODUCTS_DIR =/{print $2; exit}')
    local app_path="${built_dir}/${APP_NAME}.app"

    # Re-sign with a stable identifier-based designated requirement so macOS TCC
    # (Accessibility permission) keeps matching across rebuilds. A plain ad-hoc
    # signature pins the grant to the cdhash, which changes on every build and
    # silently breaks paste (AXIsProcessTrusted() returns false).
    local bundle_id
    bundle_id=$(/usr/libexec/PlistBuddy -c "Print CFBundleIdentifier" "${app_path}/Contents/Info.plist")
    echo "==> Re-signing with stable designated requirement (identifier=${bundle_id})"
    codesign --force --sign - \
        --entitlements "${PROJECT_DIR}/Source/QuickPaste.entitlements" \
        --requirements "=designated => identifier \"${bundle_id}\"" \
        "$app_path"

    echo "==> Relaunching $app_path"
    pkill -f "${APP_NAME}.app" || true
    sleep 1
    open "$app_path"
    echo "==> Done"
}

if [[ "${1:-}" == "--watch" ]]; then
    if ! command -v fswatch >/dev/null 2>&1; then
        echo "fswatch not found. Install with: brew install fswatch" >&2
        exit 1
    fi
    build_and_run
    echo "==> Watching Source/ for changes (Ctrl+C to stop)"
    fswatch -o -e "\.git" "$PROJECT_DIR/Source" "$PROJECT_DIR/project.yml" | while read -r _; do
        echo "==> Change detected, rebuilding"
        build_and_run || echo "==> Build failed, waiting for next change"
    done
else
    build_and_run
fi
