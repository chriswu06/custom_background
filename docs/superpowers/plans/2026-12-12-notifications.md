# Notifications Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [x]`) syntax for tracking.

**Goal:** Underlay announces what its panels see, in a feed of its own and as Mac alerts, each kind with its own switches.

**Architecture:** Small sources (calendar, terminal, Claude, Spotify) decide *what* is worth saying, as value types tested in
`UnderlayCore`. They hand a `Notice` to one `NoticeCenter`, which applies the switches, keeps the feed and passes alerts on. The app adds
the bell, the settings page and a thin wrapper around macOS's notifications.

**Tech Stack:** Swift 6, SwiftUI/AppKit, UserNotifications, Swift Testing.

**Spec:** `../specs/2026-12-12-underlay-additions-design.md`, section Notifications

## Global Constraints

- Kinds that exist now: Calendar and Tasks, Terminal, Claude, Spotify. Messages and Calls bring theirs with their panels.
- On, feed and alert all start on; Spotify starts off as a kind, with its alert off.
- Events: 10 minutes before (0, 5, 10, 15, 30 or 60); not all-day, declined or cancelled ones, nor hidden calendars.
- Tasks due today: one entry a day, not before 8:00, also across restarts. Terminal: 30 seconds or longer.
- Nothing is announced twice, nothing from before Underlay started, nothing already on screen in Front.
- The feed is in memory only. No notice text in the log or on disk. A kind whose panel is off is neither offered nor announced.
- Underlay never changes another app's notification settings. Demo mode never alerts and never asks macOS.

## What the trial showed (macOS 26.6.2)

- An app signed only ad hoc may post alerts, and the permission outlives an update.
- macOS refuses apps in temporary folders, and `UNUserNotificationCenter.current()` crashes without an app bundle (`swift run`).
- `claude agents --json` takes 0.08 s of processor time, so every 15 s is fine.
- Spotify's own broadcast names the new song. Reading it needs no permission.

## Review Focus

- The Mac wakes after an event's reminder time: say it if the event began at most 5 minutes ago, else nothing. (Task 2)
- Offline when a reminder is due: events loaded before still count. (Task 3)
- An event is moved after its reminder: it is announced again for the new time. (Task 2)
- The same event in two calendars: one reminder. (Task 2)
- A shell loop or `a; b` in the terminal: one notice when the prompt is back, not one per program. (Task 4)

---

### Task 1: Kinds, switches and the feed

**Files:** Create `Sources/UnderlayCore/Notifications/{Notice,NoticeCenter}.swift`; modify `App/AppSettings.swift`; test `NoticeCenterTests.swift`, `AppSettingsTests.swift`

**Interfaces – produces:**
- `enum NoticeKind: String, CaseIterable, Identifiable { calendar, terminal, claude, spotify }` with `title`, `panel: PanelID`, `standard: NoticePreferences`
- `struct NoticePreferences: Codable, Equatable { isOn, inFeed, asAlert: Bool }`
- `enum NoticeTarget: Equatable { day(Date), panel(PanelID, item: String?) }`
- `struct Notice: Identifiable, Equatable { id: String, kind, title: String, body: String, date: Date, target }`
- `@MainActor @Observable final class NoticeCenter`: `init(preferences: @escaping (NoticeKind) -> NoticePreferences?)` (nil: not offered), `var alert: ((Notice) -> Void)?`,
  `entries: [Notice]` newest first, `newCount: Int`, `post(_:)`, `markSeen()`, `remove(_ id:)`, `clear()`
- `AppSettings.noticePreferences(_ kind:)`, `setNoticePreferences(_:for:)`, `eventLead: Int` (minutes), `tasksAnnouncedOn: String?`

- [x] Tests: defaults per kind; saved values survive; unknown lead falls back to 10; `post` respects each switch (off: neither; feed off: alert only); nil preferences
  drop it; same `id` replaces the older entry and moves up; at most 100 entries; `newCount` counts until `markSeen`, and goes down when a new entry is removed
- [x] RED, implement, GREEN, commit `feat(notifications): kinds, switches and the feed`

### Task 2: Which events and tasks to announce

**Files:** Create `Sources/UnderlayCore/Notifications/CalendarReminders.swift`; test `CalendarRemindersTests.swift`

**Interfaces – produces:** `struct CalendarReminders`: `init(startedAt: Date)`,
`mutating func due(_ events: [CalendarEvent], lead: TimeInterval, now: Date, geometry: WeekGeometry) -> [Notice]`,
`func next(_ events:, lead:, now:, geometry:) -> Date?`, `static func tasks(_ tasks: [GoogleTask], now:, geometry:) -> Notice?`

- [x] Tests, with a fixed calendar: due exactly at `start - lead`, not a second before; only once; again after a move; not all-day, declined, cancelled or a
  `local-` placeholder; started 4 min ago and not yet said → said, 6 min ago → not; started before `startedAt` → not; same id in two calendars → one;
  title is the event's, body `14:00 – 15:00 · Room 4` (12-hour clock follows geometry; lead place only if there is one); target is the event's day;
  `next` is the earliest reminder still to come; one task → its title, body `Due today`; three → `3 tasks due today`, body lists up to three titles then `and 2 more`;
  completed tasks don't count; none → nil
- [x] RED, implement, GREEN, commit `feat(notifications): event and task reminders`

### Task 3: Watching the calendar

**Files:** Create `Sources/UnderlayCore/Notifications/CalendarWatch.swift`; modify `Store/CalendarStore.swift`, `Store/TaskStore.swift`; test `CalendarWatchTests.swift`, `CalendarStoreTests.swift`

**Interfaces – produces:**
- `CalendarStore.upcoming(hours: Int) async throws -> [CalendarEvent]`: visible calendars' events from 5 min ago on; from memory if the shown week covers them and was loaded under
  90 s ago, else from Google. `TaskStore.openTasks(on:) async throws -> [GoogleTask]`
- `@MainActor final class CalendarWatch`: `init(store:, settings:, post:, now:, sleep:)`, `start()`, `stop()`, `check() async -> Date` (when to look again, at most 60 s ahead), `problem: String?`

- [x] Tests: an answer from memory makes no request; another week on screen does; events loaded earlier are still announced when Google can't be reached; 15 minutes
  without an answer set `problem` and post one notice, a later answer clears it and says nothing; tasks wait for 8:00, once a day, `tasksAnnouncedOn` is saved, a failed load tries again;
  `check` returns the next reminder if that is sooner than a minute
- [x] RED, implement, GREEN, commit `feat(notifications): watch the calendar in every mode`

### Task 4: Long commands, Claude sessions, songs

**Files:** Create `Sources/UnderlayCore/Notifications/{CommandWatch,SessionWatch,SongWatch}.swift`; modify `Claude/ClaudeSession.swift` (add `processID`), `Terminal/ProcessSession.swift` (add `RunningProcess.parent`); tests for each

**Interfaces – produces:**
- `struct CommandWatch { mutating func update(running: String?, at: SuspendingClock.Instant) -> (program: String, duration: Duration)? }`
- `struct SessionWatch { mutating func update(_ sessions: [ClaudeSession], at: Date) -> [Notice] }`
- `struct SongWatch { mutating func update(_ info: [AnyHashable: Any], now: Date) -> Notice? }`
- `func durationText(_: Duration) -> String`: `42 s`, `2 min 14 s`, `1 h 5 min`

- [x] Tests. Command: 30 s → said, 29 s → not; `a` then `b` without the shell between is one, named after the first. Sessions: the first list says nothing; working → waiting `“name” needs you`;
  working for 30 s or more → idle or finished `“name” is done`, shorter → nothing; failed → `“name” failed`, whatever the time; a new session that already waits → said; gone → nothing.
  Songs: another track while playing → title and `Artist · Album`; pause and go on → nothing; the first one only within 3 s of its start; podcasts and ads without a name → nothing
- [x] RED, implement, GREEN, commit `feat(notifications): long commands, Claude sessions and songs`

### Task 5: The app: sources, bell, alerts

**Files:** Create `Sources/Underlay/Notifications/{MacAlerts,NoticeSources,NoticeFeedView}.swift`; modify `AppDelegate`, `OverlayController`, `PanelContent` (context `notices`, `reveal(_ item:)`), `PanelHost`, `PanelBar`,
Terminal and Claude panels, `TerminalSession` (`onActivity`)

- [x] `MacAlerts`: asks for permission at the first alert; nothing outside an app bundle or in demo mode; a click opens the target; shows alerts also while Underlay is active; Spotify silent
- [x] `NoticeSources` starts and stops the calendar, Claude (every 15 s, every 60 s while nothing runs) and Spotify sources with their switches and panels
- [x] On screen in Front means: terminal tab selected, Claude session's terminal shown or its program belongs to the frontmost app, Spotify panel shown. Events are always announced
- [x] Bell between the icons and the handle, with the number of new entries; popover with the list, remove per entry, Clear All, a button to the settings page
- [x] Demo mode posts three made-up notices
- [x] Build without warnings, full suite, lab check with captures (feed in light and dark, count, click on an entry, long command), commit `feat(notifications): bell, feed and Mac alerts`

### Task 6: Settings page

**Files:** Create `Sources/Underlay/Settings/NotificationsPage.swift`; modify `SettingsModel`, `SettingsView`

- [x] Page Notifications between Panels and Permissions. Per offered kind: switch, then feed and alert toggles, its status and what is missing; Calendar also has Remind me
- [x] The text about turning off the original app's alerts, with a button to System Settings → Notifications; the recommendation to launch at login; a warning with a button if macOS refused alerts
- [x] Switching an alert toggle on asks macOS if it hasn't been asked
- [x] Full suite, lab check with captures, commit `feat(notifications): settings page`; README and checklist; push
