#!/usr/bin/env python3
"""Decides what the Release workflow should publish.

Usage: python3 scripts/next-release.py [auto|patch|minor|major]

Prints the next version on the first line and one release note on each following line, or nothing when there is
nothing to release. Looks at everything merged since the last released version, so a release that failed or was
skipped goes out with the next one. The bump and the notes come from the merged pull requests:

  - label release:minor or release:major: bump that part instead of the patch number
  - label release:skip: don't release for this pull request alone
  - bullets under a "Release notes" heading in the description: the notes (default: the pull request's title)
"""
import json, os, pathlib, plistlib, re, subprocess, sys

REPO = os.environ.get("GITHUB_REPOSITORY", "khangnguyen2100/QuickPaste")
# Only changes to these end up in the app.
APP_PATHS = ["Source", "project.yml"]
BUMPS = ["patch", "minor", "major"]


def run(*command):
    return subprocess.run(command, check=True, stdout=subprocess.PIPE, text=True).stdout


def pull_request(sha):
    pulls = json.loads(run("gh", "api", f"repos/{REPO}/commits/{sha}/pulls"))
    return next((pull for pull in pulls if pull["merged_at"]), None)


def release_notes(pull):
    body = re.sub(r"<!--.*?-->", "", pull["body"] or "", flags=re.S)
    notes, in_section = [], False
    for line in body.splitlines():
        if heading := re.match(r"#+\s*(.*?)[\s#:]*$", line):
            in_section = heading.group(1).lower() == "release notes"
        elif in_section and (bullet := re.match(r"\s*[-*]\s+(.*\S)", line)):
            notes.append(bullet.group(1))
    return notes or [pull["title"]]


def bumped(version, bump):
    major, minor, patch = map(int, version.split("."))
    return {
        "patch": f"{major}.{minor}.{patch + 1}",
        "minor": f"{major}.{minor + 1}.0",
        "major": f"{major + 1}.0.0",
    }[bump]


def main():
    requested = sys.argv[1] if len(sys.argv) > 1 else "auto"
    if requested not in ["auto", *BUMPS]:
        sys.exit(__doc__)
    os.chdir(pathlib.Path(__file__).resolve().parent.parent)
    version = plistlib.loads(pathlib.Path("Source/Info.plist").read_bytes())["CFBundleShortVersionString"]

    log = run("git", "log", "--first-parent", "--reverse", "--format=%H %s", f"v{version}..HEAD", "--", *APP_PATHS)
    notes, seen, bump, skip = [], set(), "patch", True
    for sha, subject in (line.split(" ", 1) for line in log.splitlines()):
        if re.match(r"QuickPaste v\d", subject):
            continue  # Made by scripts/release.sh
        pull = pull_request(sha)
        if pull is None:
            notes.append(subject)
            skip = False
        elif pull["number"] not in seen:
            seen.add(pull["number"])
            labels = {label["name"] for label in pull["labels"]}
            notes += release_notes(pull)
            skip = skip and "release:skip" in labels
            bump = max([bump, *(b for b in BUMPS if f"release:{b}" in labels)], key=BUMPS.index)

    if not notes:
        print(f"The app hasn't changed since v{version}", file=sys.stderr)
    elif skip and requested == "auto":
        print(f"Every change since v{version} is labelled release:skip", file=sys.stderr)
    else:
        print(bumped(version, bump if requested == "auto" else requested), *notes, sep="\n")


main()
