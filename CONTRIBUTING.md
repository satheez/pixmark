# Contributing

## Layout

| Folder | What is in it |
|---|---|
| `mac/` | Native macOS app (Swift, AppKit). `bash mac/build.sh` builds and installs it. |
| `windows/Pixmark/` | Windows tray app and capture host (C#, .NET 8, WinForms, WebView2) |
| `windows/web/` | Windows editor and settings pages (HTML, CSS, JavaScript, no dependencies) |
| `windows/tests/` | Tests for the web pages and their logic |
| `assets/` | Logo source; `python3 scripts/make-icons.py` makes every icon file |
| `docs/` | Publishing guide, icon prompt, QA checklist, screenshots (`node scripts/make-screenshots.js` remakes them) |
| `scripts/` | Test and release helpers |

## Before a pull request

```bash
bash scripts/test-all.sh          # web logic and pages, needs Node 20+ and Chrome
./windows/build.ps1               # on Windows
bash mac/build.sh --no-install    # on a Mac
```

Then go through the parts of `docs/QA.md` that your change touches. Update `CHANGELOG.md`.

## Rules

- No network code, accounts or analytics.
- Keep idle memory small: no window and no browser open when nothing is on screen.
- Keep the Mac and Windows shortcut names, file name template and settings keys in step.
- `main` is protected; use a branch and a pull request. Releases are made by the maintainer.
