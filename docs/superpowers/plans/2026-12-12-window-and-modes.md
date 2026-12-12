# Window and Modes Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** The calendar becomes a click-through background in Translucent, is worked with in Front, and can never be off screen.

**Architecture:** The rules (mode order, opacity, frame placement, week rollover) are pure functions and store logic in `UnderlayCore`, tested there. `OverlayController` applies them to the panel. Sign-in moves from the overlay to an `AuxWindows` window.

**Tech Stack:** Swift 6, AppKit + SwiftUI, Swift Testing, macOS 14+. No new dependencies.

**Spec:** `docs/superpowers/specs/2026-12-12-underlay-additions-design.md` ("Modes")

## Global Constraints

- User-facing mode names: Invisible, Translucent, Front. Saved settings from before the rename keep working.
- Desktop widgets and the `com.apple.WindowManager` settings are never touched.
- The background stays `NSVisualEffectView` with `.hudWindow` and `.behindWindow`.
- Translucency slider: 10% to 100%, Translucent only. Front is always 100%.
- ⌥⌘K cycles Invisible → Translucent → Front → Invisible.

## Review Focus

1. A saved frame that is mostly or fully off screen (the user's own is 271 pt below the bottom edge): it must come back whole. Task 1.
2. A display unplugged while the calendar is on it, then plugged back in: it must come back to where the user put it. Tasks 1 and 3.
3. Signed out in Translucent: nothing in the overlay can be clicked, so sign-in must be reachable elsewhere. Task 4.
4. A detail popover open while switching to Translucent: it must not stay behind on the desktop. Task 3.
5. The app left running over a weekend: the background must show the new week. Task 2.

---

### Task 1: Mode rules and frame placement

**Files:** Modify `Sources/UnderlayCore/App/OverlayVisibility.swift`, `App/AppSettings.swift`; Test `AppSettingsTests.swift`, `OverlayVisibilityTests.swift`, new `PanelFrameTests.swift`

**Produces:**
- `enum OverlayVisibility: String { case invisible = "hidden", translucent = "desktop", front }`, `var title: String`
- `AppSettings.opacityRange == 0.1...1.0`
- `func panelFrame(saved: CGRect?, screens: [CGRect]) -> CGRect` (replaces `resolvePanelFrame`). `screens` are visible frames, primary first.

- [ ] **Step 1: Failing tests.** Titles; raw values `hidden`/`desktop`/`front` still decode; `front.effectiveOpacity(0.1) == 1`, `translucent.effectiveOpacity(0.1) == 0.1`; opacity clamps at 0.1; nil or under 300×200 → primary inset by 40; inside → unchanged; 271 pt below → `minY` of the screen, x unchanged; larger than the screen → the screen; on a second screen → stays there; its screen gone → inside the remaining one.
- [ ] **Step 2: See them fail.** `swift test --filter "PanelFrame|OverlayVisibility|AppSettings"`
- [ ] **Step 3: Implement.** The nearest screen is the one with the largest overlap, else the one closest to the frame's center.
- [ ] **Step 4: `swift test`, all pass. Commit** `feat(core): mode names, full-strength Front, on-screen frame placement`

### Task 2: The shown week follows the date

**Files:** Modify `Sources/UnderlayCore/Store/CalendarStore.swift`; Test `CalendarStoreTests.swift`

- [ ] **Step 1: Failing tests** with `TestClock`: current week shown, clock passes into the next week, next poll → `weekStart` is the new week; another week shown → unchanged.
- [ ] **Step 2: See them fail. Step 3: Implement** in the polling loop, before each refresh. **Step 4: pass, commit** `fix(core): the current week rolls over while the app is running`

### Task 3: The window

**Files:** Modify `OverlayController.swift`, `OverlayPanel.swift`, `WeekView.swift`, `TimeGridView.swift`, `AllDayRowView.swift`, `MenuBarController.swift`, `SettingsView.swift`, `Snapshot.swift`

**Produces:** `@Observable final class OverlayState { var isInteractive: Bool }`, read by `WeekView`.

- [ ] **Step 1: Implement.**
  - Translucent: level `CGWindowLevelForKey(.desktopWindow) + 1`, `ignoresMouseEvents = true`, never key. Front: `.floating`, accepts the mouse.
  - Not interactive: handle, week buttons and "+" are invisible (the layout does not move) and open popovers close.
  - Drop: once the mouse is up after a move or resize, place the frame with `panelFrame` and save it. Display changes re-place the saved frame without saving.
  - Menu: "Open Calendar" first (→ Front), the three mode titles, "Reset Position". Slider label 10%.
- [ ] **Step 2: Live check in `--demo`.** Window order is wallpaper < calendar < icons < widgets; a click in Translucent does not reach an event and in Front it does; the saved off-screen frame comes back whole; a drop past an edge snaps back; a popover closes on leaving Front; alpha is 1 in Front and follows the slider in Translucent.
- [ ] **Step 3: Commit** `feat(app): click-through background in Translucent, locked position, on-screen snapping`

### Task 4: Sign-in window

**Files:** Modify `SignInView.swift`, `AppDelegate.swift`, `MenuBarController.swift`

- [ ] **Step 1: Implement.** Sign-in opens in an `AuxWindows` window at launch when not signed in, from "Sign In…", and when a sign-in expires; it closes once signed in. Signed out, the overlay says "Not signed in" and where to go. While waiting for the browser the window says: "If Google says “Access blocked”, cancel here. In Google Cloud Console, open Google Auth Platform → Audience and add your account under Test users, then try again."
- [ ] **Step 2: Live check** with a temporary home folder: the window opens at launch; the overlay shows the signed-out text.
- [ ] **Step 3: Commit** `feat(app): sign-in has its own window and explains Google's blocked page`
