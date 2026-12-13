# Panels and Settings Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Front can hold several panels that the keyboard switches between, and one settings window controls them, so that the panels themselves can be built separately.

**Architecture:** Panel order, key routing, shortcuts and display preferences are plain values in `UnderlayCore`. In the app, `PanelHost` owns the panels and shows one at a time inside the existing window; each panel implements `PanelContent`. Every panel already has a stub file, so each can be filled in without touching shared files.

**Tech Stack:** Swift 6, AppKit + SwiftUI, Swift Testing, macOS 14+. No new dependencies.

**Spec:** `docs/superpowers/specs/2026-12-12-underlay-additions-design.md` ("Panels and keys", "Settings")

## Global Constraints

- The calendar is always in the list. Translucent always shows the calendar; other panels keep running.
- ← / → switch only while nothing is being typed in. ⌃⌥← / ⌃⌥→ always switch. Both pairs and ⌥⌘K can be changed.
- Front opens with nothing focused. Return or a click starts typing. Esc leaves Front only when nothing is focused.
- Settings pages: Account, Appearance, Shortcuts, Panels, Permissions, General.
- Nothing is offered that does not work yet: unbuilt panels are not listed, and "check for updates" waits for Part 12.

## Review Focus

1. A saved order or last panel that names a panel which is off, unbuilt or unknown: fall back to the calendar, no gap. Task 1.
2. A shortcut without a modifier for ⌥⌘K or the always-switch pair, or one used twice: refused with a reason. Task 1.
3. Switching from a terminal with ⌃⌥→: the key must not also reach the terminal. Task 3.
4. A popover or an editor window has the keyboard: plain arrows must not switch panels. Task 3.
5. Changing the week start while looking at a past week: that week stays on screen. Task 2.

---

### Task 1: Panel list, shortcuts, key routing

**Files:** Create `Sources/UnderlayCore/Panels/PanelID.swift`, `Panels/Shortcut.swift`; Modify `App/AppSettings.swift`; Test `PanelListTests.swift`, `ShortcutTests.swift`, `AppSettingsTests.swift`

**Produces:**
- `enum PanelID: String, CaseIterable, Codable { calendar, apps, notes, calculator, terminal, messages, vscode, claude, spotify }`, `title`, `symbolName`
- `struct PanelList { init(order: [PanelID], disabled: Set<PanelID>, built: Set<PanelID>); let ids: [PanelID]; func id(_ offset: Int, from: PanelID) -> PanelID; func resolve(_ id: PanelID?) -> PanelID }`. Switching wraps around.
- `struct Shortcut: Codable, Equatable { keyCode: UInt16, modifiers: Modifiers, keyLabel: String; var title: String }`, matching on key and modifiers only
- `struct PanelShortcuts: Codable { cycle, previous, next, previousAlways, nextAlways }`, `.standard`, `func problem(setting: Role, to: Shortcut) -> String?`
- `func panelKeyAction(keyCode:modifiers:isTyping:shortcuts:) -> PanelKeyAction` (`.switchBy(-1 / 1)`, `.focus`, `.none`)
- `AppSettings.panelOrder`, `.disabledPanels`, `.lastPanel`, `.shortcuts`

- [x] **Step 1: Failing tests** for the above: missing panels are appended in default order and unknown names dropped; wrap-around both ways; arrows while typing → `.none`; ⌃⌥→ while typing → `.switchBy(1)`; Return → `.focus` only when not typing; each refusal in Review Focus 2; saved settings survive a reload and damaged ones give defaults.
- [x] **Step 2: See them fail. Step 3: Implement. Step 4: pass, commit** `feat(core): panel list, shortcuts and key routing`

### Task 2: Display preferences

**Files:** Create `Sources/UnderlayCore/App/DisplayPreferences.swift`; Modify `AppSettings.swift`, `CalendarStore.swift` if needed, `EventDisplay.swift`, and the views that format times; Test `DisplayPreferencesTests.swift`, `CalendarStoreTests.swift`

**Produces:** `Theme { system, light, dark }`, `ClockStyle { system, twelveHour, twentyFourHour }`, `WeekStart { system, saturday, sunday, monday }`; `func displayCalendar(base: Calendar, clock:, weekStart:) -> Calendar` (sets `locale` and `firstWeekday`); `WeekGeometry.locale`. Views format with the geometry's calendar and locale only.

- [x] **Step 1: Failing tests:** en_US with 24-hour gives "15:00" and no "PM"; a 24-hour locale with 12-hour gives "PM"; week start changes `weekStart(containing:)`; `store.use` with another week start keeps the shown date range's first day on screen.
- [x] **Step 2: See them fail. Step 3: Implement. Step 4: pass, commit** `feat: light or dark, 12 or 24 hours, first weekday`

### Task 3: Panel interface and switching

**Files:** Create `Sources/Underlay/Panels/PanelContent.swift`, `PanelHost.swift`, `PanelBar.swift`, `CalendarPanel.swift`, and stubs `Apps/AppsPanel.swift`, `Notes/NotesPanel.swift`, `Calculator/CalculatorPanel.swift`, `Terminal/TerminalPanel.swift`, `VSCode/VSCodePanel.swift`, `Claude/ClaudePanel.swift`, `Spotify/SpotifyPanel.swift`; `Sources/UnderlayCore/Panels/ToolLocator.swift`, `Support/VSCodeApp.swift`; Modify `OverlayController.swift`, `OverlayPanel.swift`, `AppDelegate.swift`, `MenuBarController.swift`, `WeekView.swift`

**Produces:**

```swift
@MainActor protocol PanelContent: AnyObject {
    static var isBuilt: Bool { get }
    init(context: PanelContext)
    var view: NSView { get }              // made once, kept while the panel is on
    func focus()                          // start typing; default does nothing
    func didShow(); func didHide()        // default nothing
    var runningWork: String? { get }      // "2 terminal tabs are still running", asked before quitting or turning off
    func shutDown()                       // end processes and servers
    static func settingsView(context: PanelContext) -> AnyView?   // extra controls in Settings → Panels
}
struct PanelContext { let settings: AppSettings; let overlay: OverlayState; let showTranslucent: () -> Void }
```

- `PanelHeader(title:overlay:) { controls }`: the 38 pt top row every panel starts with. It leaves room for `PanelBar` (panel icons and the drag handle), which the host draws at the top right in Front only.
- `ToolLocator.find(_ name: String, extra: [URL]) -> URL?`; `VSCodeApp.command`, `VSCodeApp.open(file: URL, line: Int)`.

- [x] **Step 1: Failing tests** for `ToolLocator` (order, skips files that are not executable). **Step 2: Implement it.**
- [x] **Step 3: Implement** the host and switching. A local key monitor acts only when the overlay itself is key, and swallows the keys it uses. "Typing" means the first responder is inside a panel and takes text input.
- [x] **Step 4: Live check** in `--demo` with two stubs temporarily on: arrows, always-pair while a text field has focus, wrap-around, Return, Esc from a field then Esc again, popover open, Translucent shows the calendar, Front returns to the last panel, "Open Calendar".
- [x] **Step 5: Commit** `feat(app): panel interface and switching`

### Task 4: Settings window

**Files:** Replace `Views/SettingsView.swift`, `Views/CalendarsView.swift` with `Sources/Underlay/Settings/` (one file per page, `ShortcutRecorder.swift`, `Permissions.swift`); Modify `HotKey.swift`, `MenuBarController.swift`, `AppDelegate.swift`

- [x] **Step 1: Implement.**
  - Shortcuts: click, press the new keys, Esc cancels. ⌥⌘K pauses while recording. A refused, doubled or system-owned shortcut keeps the old one and says why. "Restore Defaults".
  - Panels: on/off and drag to reorder, built panels only, the calendar can't be turned off. Turning off a panel with running work asks first. A panel's own settings appear below the list.
  - Permissions: Full Disk Access is checked by opening the privacy database for reading, Accessibility with `AXIsProcessTrusted()`. Neither check shows a prompt. Refreshes while the page is open.
  - Changes apply at once, without a restart.
- [x] **Step 2: Live check** of every page. **Step 3: Commit** `feat(app): settings window with six pages`
