#!/bin/bash
set -euo pipefail
export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
cd "$(dirname "$0")"
mkdir -p .local/Core
cp ../ios/Core/Package.swift .local/Core/
mkdir -p .local/Core/Tests/CinemaCoreTests/Fixtures
cp -R ../ios/Core/Sources .local/Core/
rm -f .local/Core/Sources/CinemaCore/IntroFade.swift
patch -s -d .local/Core -p0 < Artwork.patch
cat CloudPolling.swift >> .local/Core/Sources/CinemaCore/CloudClient.swift
if [[ -n "${SPARKLE_SDK:-}" ]]; then
    : "${APP_PATH:?Specify an isolated application path}"
    swift build -c release -j 3 -Xswiftc -DCIQ_UPDATER -Xswiftc -F -Xswiftc "$SPARKLE_SDK" -Xlinker -F -Xlinker "$SPARKLE_SDK" -Xlinker -rpath -Xlinker @executable_path/../Frameworks
else
    swift build -c release -j 3
fi
bash bundle.sh
