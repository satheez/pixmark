# Pixmark for Mac

A screenshot and annotation app for macOS 13 or later. It runs entirely on your Mac:
no account, no network code and no telemetry.

## Install

```bash
xcode-select --install     # once, only if you don't have the developer tools
cd path/to/pixmark/mac
bash build.sh
```

The script compiles the app, copies it to /Applications and opens it.

On first launch the welcome window walks you through it: allow **Screen Recording**
(System Settings → Privacy & Security → Screen & System Audio Recording), then press
**Quit & Reopen**.

## Capture shortcuts (changeable in Settings)

| Action | Shortcut |
|---|---|
| Screen | ⇧⌘1 |
| Area | ⇧⌘2 |
| Active window | ⇧⌘7 |
| Repeat last area | ⇧⌘8 |
| Scrolling capture | ⇧⌘9 |
| Copy text or QR code from an area | ⇧⌘0 |
| Area after a delay (3, 5 or 10 s) | menu bar, or set your own |

**While selecting:** drag for an area, click for a window, Return for the whole screen.
Hold Space to move the selection, Shift for a square, arrows to nudge, Tab to copy the
colour under the pointer, Esc to cancel.

**Scrolling capture:** select the area, scroll slowly yourself, then press Done.

## Editor

The line under the picture explains the selected tool.

| Key | Tool | Key | Tool |
|---|---|---|---|
| V | Select | S | Spotlight (1–9 sets dimming) |
| A | Arrow (drag middle handle to bend) | B | Blur |
| L | Line | X | Pixelate |
| R | Rectangle | E | Erase |
| O | Oval | M | Magnifier |
| T | Text (⇧Return for new line) | U | Ruler (arrow keys auto-measure) |
| N | Step counter | I | Colour picker (⇧click compares contrast) |
| D | Freehand | C | Crop (Return applies) |
| H | Highlighter | | |

Other: ⌘C copy · ⌘V paste an image on top (1–9 sets its opacity) · ⌘S save ·
⇧⌘S save as · ⌘D or ⌥-drag duplicate · ⌘Z undo · pinch or ⌘-scroll to zoom ·
Esc copies and closes.

Pinned images: drag to move, scroll to resize, double-click to close.

## How windows behave

- The app's own windows are hidden while you capture, so they never appear in the picture.
- A new capture closes earlier editor windows that you have not edited (they stay in
  Recent Captures). You can turn this off under Settings → General.
- Closing a picture with edits you have not copied, saved or dragged out asks first.

## Settings

| Tab | What is there |
|---|---|
| General | Start at login, what happens after a capture, editor behaviour |
| Capture | Pointer, delay, scrolling limit, text and colour formats, recent captures |
| Shortcuts | One row per capture, with Restore Defaults |
| Output | Save folder, file name, PNG or JPEG |
| About | Version, Screen Recording status, welcome guide |

## Not included

Cloud upload, launcher integrations, URL scheme, APCA contrast, hand-drawn style,
GIF or video recording, and object removal.

## Notes

- Use **Erase** for passwords and other secrets. Blurred or pixelated text can sometimes be recovered.
- Recent captures are stored in `~/Library/Application Support/Pixmark` (can be turned off).
- A build without a certificate is signed ad hoc, so after a rebuild macOS may ask for the
  screen permission again. If capture stops working, run
  `tccutil reset ScreenCapture dev.satheez.pixmark`, open the app and allow it again.

## Coming from SnapMark, Framenib or Nibmark

Earlier test builds of this app were called SnapMark, Framenib and Nibmark. To macOS, Pixmark is
a new app: allow Screen Recording again and set your preferences again. Remove the old app
from Login Items and delete it from /Applications (`build.sh` also quits it and warns you).
Old recent captures remain in the old app's folder in
`~/Library/Application Support` until you delete them.

## Uninstall

Turn off Start at login, quit the app, then delete `/Applications/Pixmark.app` and
`~/Library/Application Support/Pixmark`.
