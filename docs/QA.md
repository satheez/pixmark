# QA checklist

Tick every line on a real machine before a release. **Status** says what has been run so far.
Nothing in the Mac (Swift) or Windows (C#) native code has been compiled or run by the
author's tools: they were written and reviewed without a Swift or .NET compiler. CI is the
first compile. Treat every native item as untested until you have ticked it.

## Already run automatically (`bash scripts/test-all.sh`)

- Drawing geometry, hit testing, handles, history budget, file name template, shortcut
  recording and conflict logic (11 unit tests)
- Windows editor in headless Chrome (28 checks): every tool draws, counters number 1 and 2,
  Shift snaps, redact covers pixels and leaves others untouched, undo and redo, select and
  delete, text add and undo, crop with annotations moved, copy and save messages carry a
  PNG, clean and dirty close flow, Esc, zoom, no console errors
- Windows settings page (20 checks): values shown, shortcut recording, refusal of bare
  keys, clear and cancel, name preview, switch and select messages

## Windows (tray app)

- [ ] CI build passes for x64 and arm64; the app stays running 8 s and reports its idle memory
- [ ] First run: tray balloon shows, icon in the tray, left click starts an area capture
- [ ] Ctrl+Alt+A area: drag, click a window, Enter whole monitor, Esc and right-click cancel
- [ ] Full screen on the monitor under the pointer; on a second monitor
- [ ] Window capture; Repeat last area; Delayed capture (countdown 3, 2, 1)
- [ ] Mixed-scale displays (100% and 150%): picture is sharp, selection lines up
- [ ] **First capture after launch opens the editor in front and drawing works at once**
- [ ] Second capture while an edited editor is open: the editor is not in the picture
- [ ] An unedited editor is replaced by the next capture; an edited one stays
- [ ] Every tool, undo/redo, text editing, crop, Delete, Ctrl+D duplicate
- [ ] Copy (paste into Paint, Teams), Save (PNG, JPEG), Save As, Pin (move, resize, close)
- [ ] OCR: English text, a QR code; text lands on the clipboard
- [ ] Close with edits: all three buttons; quit from the tray with unsaved edits
- [ ] Settings: every switch persists after restart; start with Windows adds/removes the Run key
- [ ] Shortcuts: change, clear, restore defaults, assign one used by another program (refused
      with a message), assign one used by another action (moved)
- [ ] Recent captures: appear, reopen, clear; keep-history off writes nothing
- [ ] Second launch of Pixmark.exe opens Settings in the first copy
- [ ] Memory: idle tray under about 40 MB; editor open under about 250 MB; after closing all
      windows the process drops back within a few seconds
- [ ] No WebView2 runtime installed: a clear message, no crash

## Mac

- [ ] `bash mac/build.sh` compiles with no errors; old SnapMark/Framenib/Nibmark apps are quit
- [ ] First launch: welcome window, Screen Recording permission, Quit & Reopen
- [ ] **First capture after launch opens the editor in front, drawing works, second capture
      does not contain the first drawing**
- [ ] Area, screen, window, repeat, delayed, scrolling, text/QR capture
- [ ] Two displays with different scaling
- [ ] Every editor tool, undo and redo, text editing, crop, rotate, resize, backdrop
- [ ] Close with unsaved edits (all four buttons), quit with unsaved edits
- [ ] Copy, Save (PNG, JPEG), Save As, drag into another app, pin
- [ ] Shortcuts: change, remove, restore, assign one already used
- [ ] Settings tabs: General, Capture, Shortcuts, Output, About
- [ ] Memory with Activity Monitor: idle menu-bar app small; after a large capture and
      closing the editor, memory returns close to idle; a long editing session stays flat
- [ ] Light and dark appearance; an Intel Mac for the universal build
