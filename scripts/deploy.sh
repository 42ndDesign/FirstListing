#!/usr/bin/env bash
# Copy the addon into the WoW Forever AddOns folder (from WSL). Then /reload in game (restart the game after adding files).
# Override the target with WOW_ADDONS=/mnt/x/... if your install lives elsewhere.
set -euo pipefail
cd "$(dirname "$0")/.."
DEST="${WOW_ADDONS:-/mnt/e/World of Warcraft/_forever_/Interface/AddOns}/FirstListing"
VERSION="$(git describe --tags --always --dirty 2>/dev/null || echo dev)"
mkdir -p "$DEST"
rsync -a --delete --include='*.lua' --include='*.toc' --include='*.xml' --include='/media/' --include='/media/**' --exclude='*' ./ "$DEST/"
sed -i "s/@project-version@/${VERSION}/" "$DEST/FirstListing.toc"
echo "Deployed ${VERSION} to ${DEST}. /reload in game."
