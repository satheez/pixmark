# Publishing Pixmark

## 1. Check the name

On 13 December 2026 a web search found no product or live trademark called "Pixmark". That is
**not** a trademark clearance. What the search did find:

- Registered in the US: SNAPMARK (live, class 9, Glowforge Inc) and several screenshot apps called
  Snapmark. That is why this app is not called Snapmark.
- PIXMARK appeared only as a trademark for film developing, cancelled in 1988.
- A similar name is in use: **PixMarker** (an iOS image markup app). It is different, but it will
  show up in an App Store search, and a trademark examiner could treat it as close.

Before you announce the name:

- [ ] USPTO trademark search (tmsearch.uspto.gov), classes 9 and 42
- [ ] EUIPO eSearch / TMview (tmdn.org/tmview)
- [ ] WIPO Global Brand Database (branddb.wipo.int)
- [ ] The trademark register of your own country
- [ ] Mac App Store, Microsoft Store, GitHub, Product Hunt, npm and social handles
- [ ] Domain names (pixmark.com, pixmark.app), checked at a registrar

For a paid product, ask a trademark lawyer.

To change the name or identifier, edit `mac/Resources/Info.plist` (`CFBundleName`,
`CFBundleDisplayName`, `CFBundleExecutable`, `CFBundleIdentifier`). The scripts and the
app read the name from there. Also update the documents and `AppInfo` fallback in
`mac/Sources/Forms.swift`. Settle the identifier `dev.satheez.pixmark` **before** the first
release: changing it later resets every user's permissions and settings.

## 2. Before the first release

- [ ] Test every item in the checklist below on a real Mac
- [x] Icon in `mac/Resources/icon.png` and `windows/Pixmark/Assets`
- [ ] Reverse image search the icon, and check the terms for the tool that generated it
- [ ] Choose a licence or terms of use, and add your copyright line
- [ ] Write a privacy policy (the app has no network code; say what is stored locally)
- [ ] Use your own wording and screenshots on the website. Do not use another product's
      name, text or images to describe this one

## 3. Sign and notarize (distribution from your own website)

1. Join the Apple Developer Program (paid, yearly).
2. In Xcode → Settings → Accounts → Manage Certificates, create a
   **Developer ID Application** certificate.
3. Find its exact name: `security find-identity -v -p codesigning`
4. Create an app-specific password at account.apple.com, then store it once:

   ```bash
   xcrun notarytool store-credentials pixmark \
       --apple-id "you@example.com" --team-id TEAMID
   ```

5. Build the release:

   ```bash
   SIGN_IDENTITY="Developer ID Application: Your Name (TEAMID)" \
   NOTARY_PROFILE=pixmark bash mac/release.sh
   ```

   `notarytool` comes with Xcode. The result is
   `mac/build/Pixmark-1.0.dmg`.
6. Download that file on another Mac (or a new user account) and install it as a
   stranger would.

For each new version, raise both `CFBundleShortVersionString` and `CFBundleVersion`.

## 4. Mac App Store (a separate project)

The store requires the App Sandbox. This app takes pictures by running
`/usr/sbin/screencapture`, so expect to replace that with ScreenCaptureKit and to retest
global shortcuts, saving to a chosen folder and start at login. Ship the website version
first.

## 5. Windows release

1. Raise `<Version>` in `windows/Pixmark/Pixmark.csproj`.
2. CI (or `./windows/build.ps1 -Arch x64 -Zip`, then `-Arch arm64 -Zip`) makes
   `Pixmark-<version>-win-x64.zip`, `-arm64.zip` and a `.sha256` file for each.
3. An unsigned `Pixmark.exe` triggers SmartScreen. To avoid that, sign it with a code-signing
   certificate (for example Azure Trusted Signing or an OV/EV certificate) before zipping:
   `signtool sign /fd SHA256 /tr <timestamp-url> /td SHA256 ...`.
4. The app needs the Microsoft Edge WebView2 Runtime. It ships with Windows 11 and current
   Windows 10; for older PCs link to Microsoft's installer in the release notes.
5. Test on a clean Windows 10 and Windows 11 machine, including a second monitor with a
   different scale, and an ARM64 machine if you ship that zip.

## 6. Release test checklist

The full list is in `docs/QA.md`. Short version for the Mac:

- [ ] First launch: welcome window, permission, Quit & Reopen
- [ ] **First capture after a fresh launch opens an editor in front, and drawing works**
- [ ] Capture again with an edited editor open: it is not in the new picture
- [ ] Capture while another app is full screen
- [ ] Area, screen, window, repeat, delayed, scrolling and text/QR capture
- [ ] Two displays with different scaling
- [ ] Every editor tool, undo and redo, text editing, crop, rotate, resize, backdrop
- [ ] Close with unsaved edits (all four buttons), and quit with unsaved edits
- [ ] Copy, Save (PNG and JPEG), Save As, drag into another app, pin
- [ ] Change, remove and restore shortcuts; assign one that is already used
- [ ] Light and dark appearance
- [ ] An Intel Mac, if you ship a universal build

## Worth adding next

- Automatic updates (for example the open-source Sparkle framework)
- An automated test target for the stitcher, file naming and the document undo logic
- VoiceOver labels checked on every control
- ScreenCaptureKit instead of the command line tool
- Localisation
