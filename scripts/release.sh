#!/bin/bash
set -euo pipefail

usage() {
  echo "Usage: ./scripts/release.sh <version> [release notes]"
  echo "Example: ./scripts/release.sh 0.12.0 'Release notes'"
  echo "Run from a clean main branch. The script commits the version, tags it, and pushes both."
}

if [[ $# -lt 1 || $# -gt 2 || ! "$1" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]]; then
  usage
  exit 1
fi

VERSION="$1"
TAG="v${VERSION}"
PBXPROJ="vitals.xcodeproj/project.pbxproj"
NOTES_FILE="RELEASE_NOTES.md"

if [[ "$(git branch --show-current)" != "main" ]]; then
  echo "Error: releases must be made from main" >&2
  exit 1
fi

if [[ -n "$(git status --porcelain)" ]]; then
  echo "Error: commit or discard local changes before releasing" >&2
  exit 1
fi

if git rev-parse -q --verify "refs/tags/${TAG}" >/dev/null ||
   [[ -n "$(git ls-remote --tags origin "refs/tags/${TAG}")" ]]; then
  echo "Error: ${TAG} already exists" >&2
  exit 1
fi

sed -i '' "s/MARKETING_VERSION = [^;]*;/MARKETING_VERSION = ${VERSION};/g" "$PBXPROJ"

if [[ -n "${2:-}" ]]; then
  printf '## %s\n\n%s\n' "$VERSION" "$2" > "$NOTES_FILE"
else
  printf '## %s\n\nVersion %s.\n' "$VERSION" "$VERSION" > "$NOTES_FILE"
fi

git add "$PBXPROJ" "$NOTES_FILE"
git commit -m "Release ${TAG}"
git tag "$TAG"
git push origin main "$TAG"

echo "Pushed ${TAG}. Check the GitHub Actions release workflow for the DMG."
