# Cinema iQ for macOS

## Local builds

Run `bash build.sh` for the development application at
`~/Applications/Cinema iQ Mac.app`. Its bundle ID ends in `.local`.
It uses a separate Keychain session and settings from the distribution build.
The build copies the shared Apple core before applying Mac changes.

Run `bash package-mac.sh --test` for a local disk image containing the
distribution build, Sparkle and an Applications shortcut. The script
verifies the Sparkle download against a pinned SHA-256 hash. To reuse
the archive locally, set `SPARKLE_ARCHIVE` to its path. Output goes to
`.local/exports` unless `OUTPUT_DIR` is set. Local images are ad hoc
signed. Keep them out of the public release channel.

## Distribution

The distribution identifier is `com.cinemaplus.rebuilt.mac`. The current
target is Apple Silicon on macOS 14 or later. Version and build are in
`Distribution.plist`. Increase the numeric build for each update.
Protect the private Sparkle key in the login Keychain under the account
`cinema-iq-macos`. Only its public key belongs in the repository.
Use the same signing identity and key for future releases.

Run `bash package-mac.sh --publish` for a distributable ad hoc build.
This mode produces the DMG, SHA256SUMS and a signed updates.xml. It checks
the Ed25519 signatures of both the feed and the disk image against the
embedded public key. It does not submit to Apple or upload to GitHub.
Disclose in the release notes that macOS cannot verify the developer
and that Gatekeeper may block opening the downloaded app.

For the optional notarized channel, after authorization for Apple submission, set `DEVELOPER_ID` to the exact
Developer ID Application identity and `NOTARY_PROFILE` to the name of the
notarytool Keychain profile. Run `bash package-mac.sh --notarize`.
The script submits the signed image to Apple, staples the result,
verifies the update signature and generates a signed feed. It does not
publish to GitHub.

For an approved release, test the final image on a clean Mac and
verify the signed update from the previous distributed version. Publish
the exact DMG under the tag `macos-<version>` in the public repository
`3hasnawi/Cinema-IQ`. Check the download against SHA256SUMS before
making the matching signed `macOS/updates.xml` available on main via
pull request. The feed contains the current release for this channel.
Editing the generated XML invalidates its signature.
