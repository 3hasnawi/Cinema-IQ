#!/bin/bash
set -euo pipefail
tmp="$1"
mode="$2"
app="$APP_PATH"
bin="$SPARKLE_SDK/bin"
version=$(plutil -extract CFBundleShortVersionString raw Distribution.plist)
account=cinema-iq-macos
identity=-
flags=(--timestamp=none)
suffix=""
if [[ "$mode" == --test ]];then suffix="-local-test"; fi
if [[ "$mode" == --notarize ]];then
  identity="$DEVELOPER_ID"
  flags=(--timestamp --options runtime)
  suffix=""
fi
python3 - "$app/Contents/Info.plist" <<'PY'
import sys,plistlib
p=sys.argv[1]
with open(p,'rb') as f: data=plistlib.load(f)
with open('Distribution.plist','rb') as f:data.update(plistlib.load(f))
with open(p,'wb') as f:plistlib.dump(data,f)
PY
cp "$SPARKLE_SDK/LICENSE" "$app/Contents/Resources/Sparkle-LICENSE"
cp ../ios/CinemaIQ/Resources/SWIFTSOUP-LICENSE.txt ../CAIRO-OFL.txt "$app/Contents/Resources/"
mkdir -p "$app/Contents/Frameworks"
framework="$app/Contents/Frameworks/Sparkle.framework"
ditto "$SPARKLE_SDK/Sparkle.framework" "$framework"
for target in "$framework"/Versions/B/XPCServices/*.xpc "$framework/Versions/B/Autoupdate" "$framework/Versions/B/Updater.app" "$framework" "$app"; do
    codesign --force --sign "$identity" "${flags[@]}" "$target"
done
codesign --verify --deep --strict "$app"
otool -L "$app/Contents/MacOS/CinemaMac" | grep -q '@rpath/Sparkle.framework/'
ln -s /Applications "$tmp/image/Applications"
dmg="$tmp/export/Cinema-iQ-$version-$(uname -m)$suffix.dmg"
hdiutil create -volname "Cinema iQ $version" -srcfolder "$tmp/image" -format UDZO -fs HFS+ "$dmg"
hdiutil verify "$dmg" >/dev/null
if [[ "$mode" == --notarize ]];then
    codesign --sign "$identity" --timestamp "$dmg"
    xcrun notarytool submit "$dmg" --keychain-profile "$NOTARY_PROFILE" --wait
    xcrun stapler staple "$dmg"
    xcrun stapler validate "$dmg"
fi
if [[ "$mode" != --test ]]; then
    prefix="https://github.com/3hasnawi/Cinema-IQ/releases/download/macos-$version/"
    "$bin/generate_appcast" --account "$account" --download-url-prefix "$prefix" "$tmp/export"
    feed="$tmp/export/updates.xml"
    swift VerifyUpdate.swift Distribution.plist "$feed" "$dmg"
fi
(cd "$tmp/export" && shasum -a 256 *.dmg > SHA256SUMS)
dest="${OUTPUT_DIR:-$PWD/.local/exports}/$version$suffix"
mkdir -p "$dest"
cp "$tmp/export/"{*.dmg,SHA256SUMS} "$dest/"
if [[ "$mode" != --test ]];then cp "$tmp/export/updates.xml" "$dest/"; fi
echo "$dest"
