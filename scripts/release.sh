#!/bin/bash
set -euo pipefail

# Usage:
#   bash scripts/release.sh prepare 1.2.0 "First change" "Second change"
#   bash scripts/release.sh publish [--yes]
#
# The Release workflow (.github/workflows/release.yml) runs both steps on every merge to main.

REPO="khangnguyen2100/QuickPaste"
RELEASE_FILES=(Source/Info.plist appcast.xml Casks/quickpaste.rb)

cd "$(dirname "$0")/.."

fail() { echo "ERROR: $*" >&2; exit 1; }
plist() { /usr/libexec/PlistBuddy -c "$1" Source/Info.plist; }

prepare() {
    local version="${1:-}"
    [[ "$version" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || fail "Give a version like 1.2.0"
    shift
    [ $# -gt 0 ] || fail "Give at least one release note"
    grep -q "<sparkle:shortVersionString>${version}<" appcast.xml && fail "${version} is already in appcast.xml"

    local build
    build=$(($(plist "Print CFBundleVersion") + 1))
    # Edited as text: PlistBuddy would reformat the whole file.
    python3 - "$version" "$build" "$REPO" "$(LC_ALL=C date '+%a, %d %b %Y %H:%M:%S %z')" "$@" <<'PY'
import html, pathlib, re, sys

version, build, repo, date, *notes = sys.argv[1:]

plist = pathlib.Path("Source/Info.plist")
text = plist.read_text()
for key, value in (("CFBundleShortVersionString", version), ("CFBundleVersion", build)):
    text, count = re.subn(rf"(<key>{key}</key>\s*<string>)[^<]*", lambda m: m.group(1) + value, text)
    if count != 1:
        sys.exit(f"ERROR: {key} not found in Info.plist")

items = "\n".join(f"          <li>{html.escape(note, quote=False)}</li>" for note in notes)
item = f"""    <item>
      <title>Version {version}</title>
      <sparkle:version>{build}</sparkle:version>
      <sparkle:shortVersionString>{version}</sparkle:shortVersionString>
      <description><![CDATA[
        <ul>
{items}
        </ul>
      ]]></description>
      <pubDate>{date}</pubDate>
      <enclosure
        url="https://github.com/{repo}/releases/download/v{version}/QuickPaste-v{version}.dmg"
        type="application/octet-stream"
        sparkle:edSignature="PLACEHOLDER"
        length="0"
      />
    </item>
"""
appcast = pathlib.Path("appcast.xml")
feed = appcast.read_text()
if "    <item>\n" not in feed:
    sys.exit("ERROR: no <item> found in appcast.xml")
appcast.write_text(feed.replace("    <item>\n", item + "    <item>\n", 1))
plist.write_text(text)
PY

    if ! bash scripts/build-release.sh; then
        fail "Build failed. Undo the version bump with: git checkout -- ${RELEASE_FILES[*]}"
    fi
}

# Pushes the release commit. If main moved on during the build, the release is merged on top of it: the tag has to stay
# reachable from main, and what was merged meanwhile goes out with the next release.
push_main() {
    local tag="$1"
    for _ in 1 2 3; do
        git push origin main && return 0
        git fetch origin main || continue
        git merge-base --is-ancestor FETCH_HEAD main && continue
        git checkout -q -B main FETCH_HEAD || return 1
        git merge --no-ff -m "QuickPaste ${tag}" "$tag" || { git merge --abort; return 1; }
    done
    return 1
}

publish() {
    local version tag dmg sha
    version=$(plist "Print CFBundleShortVersionString")
    tag="v${version}"
    dmg="build/QuickPaste-${tag}.dmg"

    [ -f "$dmg" ] || fail "$dmg not found. Run: bash scripts/release.sh prepare"
    grep -q 'edSignature="PLACEHOLDER"' appcast.xml && fail "appcast.xml is not signed. Run prepare again."
    sha=$(shasum -a 256 "$dmg" | awk '{print $1}')
    grep -q "sha256 \"${sha}\"" Casks/quickpaste.rb || fail "The cask doesn't match $dmg. Run prepare again."
    [ "$(git branch --show-current)" = main ] || fail "Switch to main first"
    git rev-parse -q --verify "refs/tags/${tag}" >/dev/null && fail "Tag ${tag} already exists"
    [ -z "$(git status --porcelain -- . $(printf ':!%s ' "${RELEASE_FILES[@]}"))" ] || fail "Commit your other changes first"

    if [ "${1:-}" != --yes ]; then
        [ "$(gh api "repos/${REPO}" --jq .permissions.push)" = true ] \
            || fail "The active gh account can't push to ${REPO}. Switch with: gh auth switch"
        read -r -p "Publish ${tag} to ${REPO}? [y/N] " answer
        [[ "$answer" =~ ^[Yy]$ ]] || fail "Cancelled"
    fi

    if [ -n "$(git status --porcelain -- "${RELEASE_FILES[@]}")" ]; then
        git add -- "${RELEASE_FILES[@]}"
        git commit -m "QuickPaste ${tag}"
    fi
    git tag "$tag"
    git push origin "$tag"
    # main goes last, because it serves the appcast and the cask, which both point at the DMG uploaded here.
    if ! gh release create "$tag" "$dmg" --repo "$REPO" --title "$tag" --generate-notes || ! push_main "$tag"; then
        # Nobody was offered this version yet. Take it back so that the next attempt can use the same number.
        gh release delete "$tag" --repo "$REPO" --yes || true
        git push origin --delete "$tag" || true
        git tag -d "$tag"
        fail "Could not publish ${tag}"
    fi
    echo "==> Published ${tag}"
}

case "${1:-}" in
    prepare) shift; prepare "$@" ;;
    publish) shift; publish "$@" ;;
    *) sed -n '4,6p' "$0"; exit 1 ;;
esac
