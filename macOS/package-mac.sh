#!/bin/bash
# Build locally by default. --notarize sends a signed disk image to Apple only.
set -euo pipefail
export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
cd "$(dirname "$0")"
mode="${1:---test}"
case "$mode" in
  --test|--publish) ;;
  --notarize)
    : "${DEVELOPER_ID:?Set DEVELOPER_ID to your Developer ID Application identity}"
    : "${NOTARY_PROFILE:?Set NOTARY_PROFILE to a notarytool keychain profile}"
    [[ "$DEVELOPER_ID" == "Developer ID Application: "* ]] || exit 2
    ;;
  *) exit 2 ;;
esac
mkdir -p .local
tmp=$(mktemp -d "$PWD/.local/pack.XXXXXX")
trap 'python3 -c "import shutil,sys;shutil.rmtree(sys.argv[1])" "$tmp"' EXIT
archive="$tmp/Sparkle.tar.xz"
if [[ -n "${SPARKLE_ARCHIVE:-}" ]]; then
    cp "$SPARKLE_ARCHIVE" "$archive"
else
    curl -fsSL --retry 2 https://github.com/sparkle-project/Sparkle/releases/download/2.11.0/Sparkle-2.11.0.tar.xz -o "$archive"
fi
echo "34940e60a4f8a0b1c3bcbb8a6ecc15a0708b55d0b667e9a3bfc732df354bb89e  $archive" | shasum -a 256 -c -
export SPARKLE_SDK="$tmp/sdk"
mkdir "$SPARKLE_SDK" "$tmp/image" "$tmp/export"
tar xf "$archive" -C "$SPARKLE_SDK"
account=cinema-iq-macos
bin="$SPARKLE_SDK/bin"
[[ $(uname -m) == arm64 ]] || { echo "Apple Silicon required" >&2; exit 2; }
if [[ "$mode" != --test ]];then
[[ "$("$bin/generate_keys" --account "$account" -p)" == "$(plutil -extract SUPublicEDKey raw Distribution.plist)" ]] || { echo "Update signing identity mismatch" >&2;exit 1; }
fi
export APP_PATH="$tmp/image/Cinema iQ.app"
bash build.sh
bash assemble-mac.sh "$tmp" "$mode"
