# Seasonal Decorations Implementation Plan

**Goal:** Small drawn scenes on top of the panel tabs that follow the season.

**Spec:** `../specs/2026-12-12-underlay-additions-design.md`, section Seasonal decorations

**Architecture:** Where every piece is, is a pure function of time in `UnderlayCore` (`SeasonScene`), so it can be tested, and a scene
that stands still is one fixed time. The app has one view that draws it behind the tab icons and takes no clicks, and one place that
decides whether it runs.

## Global Constraints

- Only in Front, only with more than one panel on. Otherwise no strip, no drawing, no timer.
- At most 30 pictures a second. Still with Reduce Motion or Low Power Mode; stopped while the display sleeps.
- Panels other than the calendar keep their size when the mode changes: a terminal would otherwise get a new height each time.

### Task 1: Season and setting

**Files:** Create `Sources/UnderlayCore/Seasons/Season.swift`; modify `App/AppSettings.swift`; test `SeasonTests.swift`

- [x] `Season.on(_ date:, calendar:, isSouthern:)` by whole months; `Season.isSouthern(region:)`; `Decorations` (`date`, the four seasons, `off`)
  with `season(on:calendar:isSouthern:)`; `AppSettings.decorations`, default `date`; unknown saved value → `date`

### Task 2: The scenes

**Files:** Create `Sources/UnderlayCore/Seasons/SeasonScene.swift`; test `SeasonSceneTests.swift`

- [x] Falling pieces stay inside the strip and move smoothly within one fall; the rolling thing comes now and then, crosses the whole width and
  grows or not; plants grow once and stay; piles grow, then blow away; the still time has plants, piles and pieces in view but nothing rolling

### Task 3: Drawing and setting

**Files:** Create `Sources/Underlay/Panels/DecorationView.swift`; modify `PanelHost`, `PanelBar`, `SettingsModel`, `AppearancePage`

- [x] Lab: all four seasons, day and evening, light and dark, off, one panel, mode changes, theme; clicks on the strip's icons still work
- [x] Processor use of the app and of the window server measured with and without
- [x] Full suite, README, checklist, push
