#!/bin/bash
set -euo pipefail

# Runs the unit tests. Extra arguments go to xcodebuild, for example:
#   bash scripts/test.sh -only-testing:QuickPasteTests/PanelGeometryTests

export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"
cd "$(dirname "$0")/.."

xcodegen generate
xcodebuild test -project QuickPaste.xcodeproj -scheme QuickPaste -configuration Debug "$@"
