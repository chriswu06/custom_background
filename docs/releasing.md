# Releasing Underlay

## Once: the update key

Every update is signed with a key of your own, and Underlay refuses one that isn't. It is not an Apple signature.

1. `swift build --disable-keychain` fetches the tools.
2. `.build/artifacts/sparkle/Sparkle/bin/generate_keys` puts the private key into your Keychain and prints the public one.
3. Add the public one to `Sources/Underlay/Support/Info.plist`:
   `<key>SUPublicEDKey</key><string>…</string>`
4. Keep a copy of the private key somewhere safe, such as a password manager: `generate_keys -x FILE` writes it to a file; delete that file
   afterwards. **Without the key nobody can update any more.** Never commit it.

## Each time

1. Raise `CFBundleShortVersionString` in `Info.plist`, write what is new in `docs/releases/VERSION.md`, commit and push.
2. `scripts/release.sh` runs the tests, builds for Apple silicon and Intel, and puts the zip and `appcast.xml` into `build/release`.
3. Try `build/Underlay.app`.
4. Run the `gh release create` command that the script printed. The release must be the newest one and no draft or prerelease, since
   Underlay looks at `releases/latest`.

Automatic checks are off (`SUEnableAutomaticChecks`) until the app has an Apple signature, because each unsigned update can cost the user
the permissions they gave.
