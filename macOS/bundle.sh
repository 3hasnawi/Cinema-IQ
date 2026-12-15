#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
app="${APP_PATH:-$HOME/Applications/Cinema iQ Mac.app}"
mkdir -p "$app/Contents/"{MacOS,Resources}
install -m 755 .build/release/CinemaMac "$app/Contents/MacOS/CinemaMac"
cp Info.plist "$app/Contents/"
cp ../ios/CinemaIQ/Resources/GoogleService-Info.plist "$app/Contents/Resources/"
cp ../ios/CinemaIQ/Assets.xcassets/Logo.imageset/Logo.png "$app/Contents/Resources/"
cp ../app/src/main/res/font/cairo_regular.ttf "$app/Contents/Resources/"
cp ../app/src/main/res/drawable-nodpi/tv_signature_*.png ../app/src/main/res/raw/tv_signature_chime.m4a "$app/Contents/Resources/"
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer xcrun swift MacIcon.swift
iconutil -c icns .local/Cinema.iconset -o "$app/Contents/Resources/Cinema.icns"
strip -x "$app/Contents/MacOS/CinemaMac"
if [[ -z "${APP_PATH:-}" ]]; then codesign --force -s - "$app"; fi
