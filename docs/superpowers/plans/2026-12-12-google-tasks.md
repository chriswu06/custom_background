# Google Tasks Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Google tasks with a date show in the week and can be created, edited, completed, deleted and moved.

**Architecture:** `GoogleTasksClient` shares one authorized connection with the calendar client. A separate `TaskStore`, owned by `CalendarStore` and refreshed beside it, holds lists and tasks, so a Tasks failure stays out of the calendar. Tasks are drawn in the all-day row.

**Tech Stack:** Swift 6, SwiftUI, Swift Testing. No new dependencies.

**Spec:** `docs/superpowers/specs/2026-12-12-underlay-additions-design.md` ("Google Tasks in the calendar")

## Global Constraints

- Scopes asked for: `https://www.googleapis.com/auth/calendar` and `https://www.googleapis.com/auth/tasks`.
- `due` is a date: only its first ten characters count, and it is never shifted by a time zone.
- List requests send `showCompleted`, `showHidden` (tasks completed in Google's own apps) and `showAssigned`.
- Pending means open and due in the 365 days before today.

## Review Focus

1. An existing sign-in without the Tasks permission: calendar unchanged, no error banner, no repeated requests. Tasks 1, 2.
2. West of UTC, a task due on the 12th must not show on the 11th. Task 1.
3. Moving a task to another list works but the following edit fails: the task must not vanish or double. Task 2.
4. Leaving Calendar unticked on Google's page: the working sign-in must survive. Task 1.
5. Many tasks on one day: the hours below must stay usable. Task 3.

---

### Task 1: Model, client, permission

**Files:** Create `Sources/UnderlayCore/Models/GoogleTask.swift`, `API/GoogleConnection.swift` (moved out of `GoogleCalendarClient`), `API/TaskService.swift`, `API/GoogleTasksClient.swift`; Modify `OAuth/OAuthURLs.swift`, `OAuth/AuthSession.swift`, `App/AccountSession.swift`; Test `GoogleTasksClientTests.swift`, `AuthSessionTests.swift`, `AccountSessionTests.swift`

**Produces:** `GoogleTask`, `GoogleTaskList`, `TaskBody`, `TaskDraft`; `protocol TaskService { taskLists(); tasks(listID:from:through:includeCompleted:); insert; patch; move(taskID:from:to:); delete }` with days as `YYYY-MM-DD`; `TasksUnavailable { needsPermission, apiOff }`; `AccountSession.signInAgain()`, `isSigningInAgain`.

- [ ] Failing tests: query values; paging; `due` written as `2026-12-12T00:00:00.000Z` and read as Dec 12 in New York; move request; 404 on delete is fine; the two 403 reasons map to `TasksUnavailable`; both scopes in the sign-in URL; a sign-in without the calendar scope is refused and keeps the old token; `signInAgain` replaces the store on success and keeps it on failure.
- [ ] Implement, pass, commit `feat(core): Google Tasks client and permission`

### Task 2: Task store and layout

**Files:** Create `Sources/UnderlayCore/Store/TaskStore.swift`; Modify `Store/CalendarStore.swift`, `Layout/EventLayout.swift`, `App/AppSettings.swift`; Test `TaskStoreTests.swift`, `EventLayoutTests.swift`

**Produces:** `TaskStore { lists, tasks, access, banner, hiddenListIDs; visibleTasks; pending(before:); create, update, setCompleted, move(_:toDay:), delete }`; `CalendarStore.tasks: TaskStore?`; `layoutTasks(_:below:weekStart:geometry:)`; `AppSettings.hiddenTaskListIDs`

- [ ] Failing tests: week and pending loads merge without doubles; pending asked for only in the current week; permission missing → `access == .needsPermission`, calendar events still load, no second request; optimistic create, complete, move, delete with rollback and banner; list change moves then patches; a patch that fails after the move reloads; a refresh that started before a write is dropped and repeated; rows below events.
- [ ] Implement, pass, commit `feat(core): tasks stay in sync with the week`

### Task 3: Views

**Files:** Create `Sources/Underlay/Views/TaskViews.swift` (chip, detail, pending list), `TaskEditorView.swift`, `Sources/UnderlayCore/Demo/DemoTaskService.swift`; Modify `AllDayRowView.swift`, `WeekView.swift`, `AppDelegate.swift`, `CalendarsView.swift`, `Prompts.swift`

- [ ] Implement. The all-day area shows at most six rows and scrolls beyond that.
- [ ] Live check in `--demo`: shown on the right days; circle; details; edit; new; drag to another day; list change; delete; assigned task asks; pending entry; nothing clickable in Translucent.
- [ ] Commit `feat(app): Google tasks in the week`
