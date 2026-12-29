<p align="center">
  <img src="windows/Pixmark/Assets/icon.png" width="120" alt="Pixmark logo">
</p>

<h1 align="center">Pixmark</h1>

<p align="center">
  <b>Take a screenshot, mark it up, and share it. In a few seconds.</b><br>
  For Mac and Windows. Free and open source. Everything stays on your computer.
</p>

<p align="center">
  Website: <a href="https://satheez.dev/apps/pixmark/">https://satheez.dev/apps/pixmark/</a>
</p>

<p align="center">
  <img src="docs/screenshots/editor.png" width="860" alt="The Pixmark editor: a screenshot with a red box, arrow, numbered circles, a text label and a blurred e-mail address">
</p>

## What is it?

Pixmark lives in your menu bar (Mac) or system tray (Windows). Press a shortcut, drag a box
around anything on your screen, and a small editor opens with your picture. Draw arrows, add
notes and numbers, hide private details, then copy the result or save it.

It is made for the everyday jobs: reporting a bug, giving feedback on a design, writing a
how-to, or sending a quick "look at this" to a colleague.

- **Private.** No account, no upload, no tracking. Pixmark has no network code at all.
- **Light.** Nothing is open when you are not using it, so it stays out of your memory.
- **Quick.** One shortcut to capture, one key to pick a tool, one key to copy.
- **Free.** MIT licence, no limits, no watermark.

## Install

Download the file for your system from the [Releases page](../../releases/latest). Both apps are
free and need no account. They are not signed yet, so your computer shows a one-time warning
on first launch (steps below).

### Windows 10 or 11

1. Download `Pixmark-1.0.0-win-x64.zip` (or `-arm64` for ARM PCs) from Releases and unzip it anywhere.
2. Double-click `Pixmark.exe`. A small icon appears in the tray (click `^` by the clock if it is hidden).
3. Windows may show a blue **SmartScreen** warning because the app is not signed yet. Click
   **More info → Run anyway**.

Pixmark needs the *Microsoft Edge WebView2 Runtime*. It is already on Windows 11 and on up-to-date
Windows 10. If Pixmark says it is missing, install it from Microsoft.

To build it yourself, install the [.NET 8 SDK](https://dotnet.microsoft.com/download) and run
`./windows/build.ps1` in PowerShell. The program is created in `windows/dist/x64`.

### Mac (macOS 13 or later)

**Easiest: download it.**

1. Download `Pixmark-1.0.0-mac.zip` from Releases, unzip it and drag **Pixmark** into Applications.
2. Open it. macOS says it cannot check the app because it is not signed yet. Open
   *System Settings → Privacy & Security*, scroll down, click **Open Anyway** next to Pixmark,
   then confirm.
3. On first launch allow **Screen Recording** (see below).

**Or build it yourself:**

```bash
xcode-select --install      # only once, if you have never installed developer tools
git clone https://github.com/satheez/pixmark.git
cd pixmark/mac
bash build.sh
```

The script builds Pixmark, puts it in your Applications folder and opens it. On first launch it
asks for **Screen Recording** permission. Allow it in *System Settings → Privacy & Security →
Screen & System Audio Recording*, then choose **Quit & Reopen**. Pixmark needs this permission
because macOS will not let any app see your screen without it. Nothing is recorded or sent.

## Your first screenshot

1. Press the **area** shortcut: `Ctrl + Alt + A` on Windows, `⇧⌘2` on Mac.
2. **Drag** a box around what you want. Or **click a window** to pick it, or press **Enter** for the whole screen. `Esc` cancels.
3. The editor opens. Press a letter to pick a tool, for example `A` for an arrow, and draw.
4. Press **Copy** (or `Ctrl/⌘ + C`), then paste into your chat, e-mail or document.

That is all. Use **Save** if you want a file.

## Shortcuts

You can change every one of them in Settings.

| What it does | Windows | Mac |
|---|---|---|
| Capture an area | `Ctrl + Alt + A` | `⇧⌘2` |
| Capture the whole screen | `Ctrl + Alt + F` | `⇧⌘1` |
| Capture a window | `Ctrl + Alt + W` | `⇧⌘7` |
| Repeat the last area | `Ctrl + Alt + R` | `⇧⌘8` |
| Capture after a short delay | `Ctrl + Alt + D` | menu bar |
| Copy text (or a QR code) from the screen | `Ctrl + Alt + T` | `⇧⌘0` |
| Scrolling capture of a long page | not on Windows yet | `⇧⌘9` |

## The editor

Press the key to pick a tool. The hint at the bottom tells you what the tool does.

| Key | Tool | Key | Tool |
|---|---|---|---|
| `V` | Select and move | `H` | Highlighter |
| `A` | Arrow | `B` | Blur |
| `L` | Line | `X` | Pixelate |
| `R` | Rectangle | `E` | Erase (solid black box) |
| `O` | Oval | `C` | Crop (`Enter` applies) |
| `T` | Text | `N` | Numbered step |
| `D` | Freehand | | |

Also: `Ctrl/⌘+Z` undo · `Ctrl+Y` or `Ctrl/⌘+Shift+Z` redo · `Delete` removes the selected item ·
`Ctrl/⌘+D` duplicate · `Ctrl/⌘+S` save · `Esc` closes. Hold `Shift` to draw straight lines
and perfect squares and circles.

> **Hiding secrets:** use **Erase**, not Blur or Pixelate, for passwords and keys. Blurred
> text can sometimes be recovered; a black box cannot.

The Mac version also has a spotlight, magnifier, ruler, colour picker and a bendable arrow.

## Settings

<p align="center">
  <img src="docs/screenshots/settings-shortcuts.png" width="420" alt="Settings, Shortcuts page">
  <img src="docs/screenshots/settings-general.png" width="420" alt="Settings, General page">
</p>

Settings are split into **General** (start with your computer, what happens after a capture),
**Capture**, **Shortcuts**, **Output** (save folder, file name, PNG or JPEG) and **About**.
The pictures above are from Windows.

## Questions

**Does Pixmark send my screenshots anywhere?** No. It has no network code. Your pictures go to
your clipboard and to the folder you choose, and nowhere else.

**Where are my files?** Saved pictures go to the folder in *Settings → Output* (by default a Pixmark folder
inside Pictures). Pixmark also keeps the last 20 captures so you can reopen one; you can turn
that off or clear it in Settings. On Windows these are in `%LOCALAPPDATA%\Pixmark`.

**Why does it use so little memory?** When no editor or settings window is open, Pixmark is only a
tray icon. Windows are created when needed and fully released when closed.

**A shortcut does nothing.** Another program may already use it. Open *Settings → Shortcuts* and
choose another. Pixmark tells you if a shortcut is taken.

**Mac: "capture does not work after I rebuilt the app".** A build without a developer
certificate is signed locally, so macOS may forget the permission. Run
`tccutil reset ScreenCapture dev.satheez.pixmark`, open Pixmark and allow it again.

**How do I uninstall?** Turn off *Start with Windows/at login* in Settings, quit from the tray
or menu bar, then delete the app. Windows: also delete `%APPDATA%\Pixmark` and
`%LOCALAPPDATA%\Pixmark`. Mac: also delete `~/Library/Application Support/Pixmark`.

**Something is broken.** Please [open an issue](../../issues/new/choose) with your system and what
you did. Pixmark is new, and bug reports are very welcome.

## What works today

| | Mac | Windows |
|---|---|---|
| Area, screen, window, repeat, delayed capture | yes | yes |
| Copy text or QR code from the screen | yes | yes (text) |
| Scrolling capture | yes | not yet |
| Annotation tools | 17 | 13 |
| Pin a picture on screen | yes | yes |
| Recent captures | yes | yes |

Windows "capture a window" takes the area where that window is, so a window on top of it would
be in the picture.

The editor and settings logic is covered by automated tests. The native Mac and Windows programs
are built by the project's CI; please report anything that looks wrong on your system.

## For developers

```
mac/        macOS app (Swift, AppKit)
windows/    Windows app (C#, .NET 8, WinForms) and the HTML editor and settings pages
docs/       publishing guide, icon prompt, QA checklist, screenshots
scripts/    tests, release and icon helpers
assets/     logo source
```

`bash scripts/test-all.sh` runs the web tests. See [CONTRIBUTING.md](CONTRIBUTING.md),
[docs/QA.md](docs/QA.md) and [docs/PUBLISHING.md](docs/PUBLISHING.md).

## Licence

[MIT](LICENSE). Third-party components are listed in [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md).
