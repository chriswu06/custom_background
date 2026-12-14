# Releasing Underlay

## Once: the update key

Every update is signed with a key of your own, and Underlay refuses one that isn't. It is not an Apple signature.

Run this in Terminal, with the Mac unlocked. macOS may ask for your Mac password when a tool uses the key; choose Always Allow.

1. Go to the project. If the folder `.build/artifacts/sparkle` is missing, `swift build --disable-keychain` fetches the tools.

   ```sh
   cd ~/Studio/custom_background
   ```

2. Create the key. The private part goes into your login Keychain; what is printed is the public part. Running it again never replaces
   the key.

   ```sh
   .build/artifacts/sparkle/Sparkle/bin/generate_keys
   ```

3. Put the public part into `Info.plist` (only once):

   ```sh
   KEY=$(.build/artifacts/sparkle/Sparkle/bin/generate_keys -p) && sed -i '' "s|^    <key>SUFeedURL</key>|    <key>SUPublicEDKey</key><string>$KEY</string>\\n&|" Sources/Underlay/Support/Info.plist
   ```

   This must show one added line:

   ```sh
   git diff Sources/Underlay/Support/Info.plist
   ```

4. Back up the private part, as described below.
5. Commit the public part:

   ```sh
   git commit -m "build: the public update key" Sources/Underlay/Support/Info.plist
   ```

   ```sh
   git push
   ```

### Backing up the key

**If the key is lost, installed copies of Underlay can no longer update themselves. Whoever has it can sign updates.** Never commit it or send it.

1. If Underlay's Clipboard panel is recording, press Pause there, as it would keep the key.
2. Write the key to a file that only you can read:

   ```sh
   (umask 077; .build/artifacts/sparkle/Sparkle/bin/generate_keys -x ~/underlay-update-key.txt)
   ```

3. Copy it, and paste it into a new entry in your password manager:

   ```sh
   pbcopy < ~/underlay-update-key.txt
   ```

4. Check the backup: copy the key from the password manager, then run both commands. They must print the same line.

   ```sh
   pbpaste | .build/artifacts/sparkle/Sparkle/bin/sign_update -p --ed-key-file - Package.swift
   ```

   ```sh
   .build/artifacts/sparkle/Sparkle/bin/sign_update -p Package.swift
   ```

5. Only if they match, delete the file and empty the clipboard:

   ```sh
   rm ~/underlay-update-key.txt
   ```

   ```sh
   pbcopy < /dev/null
   ```

6. Let the Clipboard panel record again.

On another Mac, save the key from the password manager in a file, run `generate_keys -f FILE`, and delete the file.

## Each time

1. Raise `CFBundleShortVersionString` in `Info.plist`, write what is new in `docs/releases/VERSION.md`, commit and push.
2. `scripts/release.sh` runs the tests, builds for Apple silicon and Intel, runs the security check, and puts the zip and `appcast.xml` into `build/release`.
3. Try `build/Underlay.app`.
4. Run the `gh release create` command that the script printed. The release must be the newest one and no draft or prerelease, since
   Underlay looks at `releases/latest`.

Automatic checks are off (`SUEnableAutomaticChecks`) until the app has an Apple signature, because each unsigned update can cost the user
the permissions they gave.
