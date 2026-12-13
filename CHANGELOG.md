# Changelog

## 1.0.0 (unreleased)

First release under the name **Pixmark** (earlier test builds were called SnapMark, Framenib and Nibmark).

### Added
- Windows version (tray app, global shortcuts, area, full screen, window, repeat, delayed
  capture, OCR, annotation editor, pinned pictures, recent captures, settings).
- One repository for Mac and Windows, with CI that builds both and runs the web tests.
- New logo: a capture frame with a trail of pixels ending in one coral marked pixel.

### Changed
- Mac: lower memory use. Cropped captures no longer keep the whole frozen screen alive; undo
  history is limited by size; caches are released when the editor loses focus; closed
  windows are released.
- Mac: Settings regrouped into General, Capture, Shortcuts, Output and About.
- Mac: shortcut signature and bundle identifier changed (`dev.satheez.pixmark`), so macOS
  treats it as a new app and asks for Screen Recording again.

### Fixed
- Mac: first drawing after a capture did nothing, and the second included the first in the
  copied picture.
