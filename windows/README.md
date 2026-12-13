# Pixmark for Windows

A tray app for Windows 10 (1903) and Windows 11 that captures, marks up and copies your
screen. Everything stays on the PC: no account, no upload, no telemetry.

It is a small C# (WinForms, .NET 8) program that owns the tray icon, global shortcuts and
screen capture. The editor and the settings pages are plain HTML in `web/`, shown with
Microsoft Edge WebView2 (already part of Windows 11, and of current Windows 10).

## Install

Download `Pixmark-win-x64.zip` (or `-arm64`) from Releases, unzip it anywhere and run
`Pixmark.exe`. Build from source:

```powershell
# needs the .NET 8 SDK
./windows/build.ps1                # builds to windows/dist/x64
./windows/build.ps1 -Arch arm64
./windows/build.ps1 -Zip           # also makes a release zip with a SHA-256 file
```

Windows SmartScreen will warn about an unsigned `Pixmark.exe`. See `docs/PUBLISHING.md`
for code signing.

## Shortcuts (changeable in Settings)

| Action | Shortcut |
|---|---|
| Area | Ctrl + Alt + A |
| Full screen (monitor under the pointer) | Ctrl + Alt + F |
| A window | Ctrl + Alt + W |
| Repeat last area | Ctrl + Alt + R |
| Area after a delay | Ctrl + Alt + D |
| Copy text from an area (OCR) | Ctrl + Alt + T |

While selecting: drag for an area, click a window, Enter for the whole monitor, Esc or
right-click to cancel.

## Editor

Select (V), Arrow (A), Line (L), Rectangle (R), Oval (O), Text (T), Step counter (N),
Freehand (D), Highlighter (H), Blur (B), Pixelate (X), Erase (E), Crop (C, Enter applies).
Ctrl+C copy · Ctrl+S save · Ctrl+Shift+S save as · Ctrl+D duplicate · Ctrl+Z / Ctrl+Y undo
and redo · Ctrl + scroll zoom · Esc closes (and copies, if you turned that on).

## What the Windows version does not have yet

The Mac version also has spotlight, magnifier, ruler, colour picker, scrolling capture and
a bendable arrow. Capturing "a window" on Windows takes the screen area under that window,
so another window on top of it appears in the picture.

## How it keeps memory low

- With no window open, the tray process holds no browser at all.
- The editor and settings each start their own WebView2 and dispose it on close, then the
  process trims its working set.
- The captured picture is handed to the page as a temporary file, not as a huge string.
- Undo history is limited by size as well as by count.

## Where things are stored

| What | Where |
|---|---|
| Settings | `%APPDATA%\Pixmark\settings.json` |
| Recent captures (20 at most) | `%LOCALAPPDATA%\Pixmark\History` |
| Browser data | `%LOCALAPPDATA%\Pixmark\WebView2` |
| Start with Windows | `HKCU\Software\Microsoft\Windows\CurrentVersion\Run` |

Uninstall: turn off Start with Windows, quit from the tray menu, delete the folder and the
two data folders above.

## Tests

```bash
node --test windows/tests/core.test.js                       # drawing and shortcut logic
NODE_PATH=$(npm root -g) node windows/tests/editor.e2e.js    # the editor in headless Chrome
NODE_PATH=$(npm root -g) node windows/tests/settings.e2e.js  # the settings page
```

Needs Node 20+ and `npm i -g playwright` plus a Chrome or Chromium. The C# host is built
and smoke-tested by CI on a Windows runner (`.github/workflows/ci.yml`).
