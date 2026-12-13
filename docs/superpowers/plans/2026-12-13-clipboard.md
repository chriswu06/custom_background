# Clipboard Panel Implementation Plan

**Goal:** A history of what is copied on this Mac: look through it, copy again, delete.

**Spec:** `../specs/2026-12-12-underlay-additions-design.md`, section Clipboard

**Architecture:** `UnderlayCore/Clipboard` has everything that decides: what may be read (`ClipboardCapture`), what is kept and for how
long (`ClipboardHistory`), and the files (`ClipboardDisk`). The system's clipboard is behind `ClipboardBoard`, so tests and the demo never
touch the real one. Recording goes on without the panel being open: the host tells each panel type when it is turned on or off.

## What macOS does (checked 2026-12-13 on macOS 26.6.2)

- `NSPasteboard.accessBehavior` is `.alwaysAllow` for an app that was never asked: the question exists but is switched off. With the
  default `EnablePasteboardPrivacyDeveloperPreview` the same app gets `.default` (never asked).
- So there is nothing to allow today. Where macOS does ask, the panel records only with `.alwaysAllow`.
- Settings page: `x-apple.systempreferences:com.apple.preference.security?Privacy_Pasteboard`

## Global Constraints

- The marks are checked before any content is read, again after reading, and once more half a second later, since an app may add a mark
  after the text.
- Nothing about the content in logs, errors or notices.
- No test, demo or lab run reads or writes the general clipboard.
- Also left out: what was copied on another device (`com.apple.is-remote-clipboard`). Reading it would fetch it over the network.

### Task 1: What is taken

**Files:** Create `ClipboardContent.swift`, `ClipboardItem.swift`, `ClipboardBoard.swift`, `ClipboardCapture.swift`; test `ClipboardCaptureTests.swift`

- [x] Marks: nothing is read; a mark or change that comes while reading discards it
- [x] Kinds: files, picture, link, text, other; files keep only their references; promised files and large contents are left out
- [x] A TIFF is kept as PNG and comes back as both

### Task 2: Files and history

**Files:** Create `ClipboardDisk.swift`, `ClipboardHistory.swift`; test `ClipboardHistoryTests.swift`

- [x] One folder for each item, for this user only, not in Time Machine; broken ones are removed
- [x] Start, pause, resume, launch: what was copied before is never added; access is needed before anything is read
- [x] Same thing again moves up; caps by number and size; own copies aren't recorded twice; deleting and Clear All remove the files
- [x] Selection by click, ⇧, ⌘, arrows, all

### Task 3: The panel

**Files:** Create `SystemClipboard.swift`, `ClipboardDemo.swift`, `Sources/Underlay/Panels/Clipboard/*`; modify `PanelID`, `PanelContent`, `PanelHost`, `PermissionsPage`, `Prompts`

- [x] Lab: start page, list with all kinds, selection, delete, clear, pause, settings, permission states, light and dark
- [x] Full suite, README, spec, checklist, push
