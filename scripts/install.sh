#!/usr/bin/env bash
set -euo pipefail

REPO_URL="${ILAND_REPO_URL:-https://github.com/Mohan-das457/Mount.git}"
BRANCH="${ILAND_BRANCH:-main}"
INSTALL_DIR="/Applications/iland.app"

if [[ "$(uname -s)" != "Darwin" ]]; then
    echo "iland requires macOS (Darwin)." >&2
    exit 1
fi

if ! command -v swift >/dev/null 2>&1; then
    echo "Swift toolchain not found. Install Xcode or Command Line Tools first:" >&2
    echo "  xcode-select --install" >&2
    exit 1
fi

SCRIPT_DIR=""
if [[ -n "${BASH_SOURCE[0]:-}" && -f "${BASH_SOURCE[0]}" ]]; then
    SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
fi

CLEANUP_DIR=""
cleanup() {
    if [[ -n "$CLEANUP_DIR" && -d "$CLEANUP_DIR" ]]; then
        rm -rf "$CLEANUP_DIR"
    fi
}
trap cleanup EXIT

if [[ -n "$SCRIPT_DIR" && -f "$SCRIPT_DIR/../Package.swift" ]]; then
    ROOT_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
    echo "Building iland from local checkout: $ROOT_DIR"
else
    if ! command -v git >/dev/null 2>&1; then
        echo "git is required to clone $REPO_URL." >&2
        exit 1
    fi
    CLEANUP_DIR="$(mktemp -d "${TMPDIR:-/tmp}/iland-install.XXXXXX")"
    ROOT_DIR="$CLEANUP_DIR/Mount"
    echo "Cloning $REPO_URL ($BRANCH)..."
    git clone --depth 1 --branch "$BRANCH" "$REPO_URL" "$ROOT_DIR"
fi

chmod +x "$ROOT_DIR/scripts/build-app.sh" "$ROOT_DIR/scripts/generate-icon.swift"
"$ROOT_DIR/scripts/build-app.sh"

BUILT_APP="$ROOT_DIR/build/iland.app"
if [[ ! -d "$BUILT_APP" ]]; then
    echo "Build failed: $BUILT_APP not found." >&2
    exit 1
fi

pkill -f "iland.app/Contents/MacOS/iland" >/dev/null 2>&1 || true
sleep 0.3

if [[ -w "/Applications" ]]; then
    rm -rf "$INSTALL_DIR"
    cp -R "$BUILT_APP" "$INSTALL_DIR"
else
    echo "Administrator permission required to copy to /Applications..."
    sudo rm -rf "$INSTALL_DIR"
    sudo cp -R "$BUILT_APP" "$INSTALL_DIR"
fi

xattr -cr "$INSTALL_DIR" >/dev/null 2>&1 || true
open "$INSTALL_DIR"

echo ""
echo "iland is installed and running at $INSTALL_DIR!"
echo "Tips:"
echo "  • Press Option+Space (⌥Space) or hover the notch to expand."
echo "  • Enable 'Launch at Login' and 'RGB Light' in Notch Settings or the menu bar icon."
