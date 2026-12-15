# Underlay (Desktop Calendar Overlay) Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** A menu-bar macOS app that draws a translucent, editable Google Calendar week view on the desktop, above the Aerial wallpaper and below normal windows.

**Architecture:** A Swift Package with two targets. `UnderlayCore` holds everything that can be unit-tested: models, OAuth (loopback + PKCE), the Google Calendar REST client, the `CalendarStore` with optimistic writes, and the layout and drag math. `Underlay` is a thin AppKit and SwiftUI executable that owns the desktop-level `NSPanel`, the menu bar item, the hotkey and the views. A shell script turns the release binary into an ad-hoc-signed `.app`.

**Tech Stack:** Swift 6.4 (Swift 6 language mode), SwiftPM, AppKit, SwiftUI, Observation, Network.framework (`NWListener`), CryptoKit, Security (Keychain), Carbon (`RegisterEventHotKey`), ServiceManagement (`SMAppService`), Swift Testing (`import Testing`). No third-party dependencies.

**Spec:** `docs/superpowers/specs/2026-12-11-desktop-calendar-overlay-design.md`

## Global Constraints

- Minimum macOS 14 (`.macOS(.v14)`); Swift 6 language mode (`swiftLanguageModes: [.v6]`). Builds with Xcode 27 / Swift 6.4 on Apple Silicon, macOS 26.6.
- No third-party dependencies, no Xcode project, no GoogleSignIn SDK. `open Package.swift` must still open in Xcode.
- OAuth scope is exactly `https://www.googleapis.com/auth/calendar`. Redirect is `http://127.0.0.1:<random port>`. PKCE uses `S256`.
- The refresh token lives only in the login Keychain (generic password). The access token lives only in memory.
- The OAuth client JSON is copied to `~/Library/Application Support/Underlay/client_secret.json` with mode `0600`. It is never bundled. `client_secret*.json` and `build/` are git-ignored.
- Window level is `kCGDesktopIconWindowLevel + 1` in Desktop and `.floating` in Front. Collection behavior is `[.canJoinAllSpaces, .stationary, .ignoresCycle]`. Main display only.
- The default opacity is 0.85. Front opacity is `max(userOpacity, 0.95)`. The default frame is the main screen's `visibleFrame.insetBy(dx: 40, dy: 40)`.
- The visibility cycle is Hidden → Desktop → Front → Hidden on ⌥⌘K. Esc in Front goes to Desktop. Clicking outside does not change the state. With no saved state, the app starts in Desktop.
- The network is polled at most once every 60 s, and never while Hidden. There is no constant redraw loop: the now-line updates once a minute.
- Snapping is 15 minutes, the minimum event length is 15 minutes, the resize hit zone is the bottom 6 pt, and a drag under 4 pt counts as a click.
- Every write is optimistic. A failed write rolls back that change and shows Google's error message in a banner.
- Writes send RFC 3339 `dateTime` plus an IANA `timeZone` (the system zone), or `date` (`yyyy-MM-dd`) for all-day events, whose end date is exclusive.
- `conferenceDataVersion=1` is sent on every insert and patch. Meet uses `conferenceSolutionKey.type = "hangoutsMeet"` with a UUID `requestId`.
- Bundle ID `local.underlay.Underlay`, `LSUIElement = YES`, app name "Underlay".

**Two deliberate additions to the spec:**
1. `events.get` is added to the endpoint list. Moving "All events" in a recurring series needs the series master's start and end, and `singleEvents=true` listings never include the master.
2. HTTP is reached through a small `HTTPTransport` protocol, implemented by `URLSession` and by an in-memory fake in tests, instead of a stubbed `URLProtocol`. This lets Swift Testing run tests in parallel without shared static state.

**Two decisions the spec leaves open, made here:**
- RSVP patches use `sendUpdates=all`, so the organizer gets the usual "Accepted: …" email, as when you RSVP on calendar.google.com. Task 16 checks against the real account that only the organizer is emailed. If other guests are emailed too, switch to `none` and note it in the commit.
- The Meet toggle both adds and removes a link. Turning it off on an event that has Meet sends `"conferenceData": null` in the patch, which Google requires to remove conferencing.

## Review Focus

1. **Calendar IDs that contain `#`** (`en.usa#holiday@group.v.calendar.google.com`, `addressbook#contacts@…`). They must be percent-encoded as `%23` in the path, or the request silently hits the wrong URL and those calendars never load. Pinned in Task 7.
2. **DST weeks** (the US switches on 2026-11-01 and 2027-03-14). A week then has a 23- or 25-hour day, a drag across the change must land on the wall-clock time the user dropped it at, and a series shift must not slip by an hour. Pinned in Tasks 3 and 4.
3. **A refresh landing while a write is in flight, or a week change mid-fetch.** A rollback must restore only the event it changed, not overwrite newer data. A fetch for a week the user has already left must be discarded. Pinned in Task 9.
4. **Events that cross midnight, multi-day all-day events, and the exclusive all-day end date.** A one-day all-day event (`end.date` = next day) must occupy exactly one column. A 22:00–02:00 event must appear on both days, clipped. Pinned in Task 3.
5. **The saved panel frame after a display change** (an external monitor unplugged, a resolution change). A frame that no longer fits the main screen must fall back to the default instead of opening off-screen. Pinned in Task 11.

---

## File Structure

```
Package.swift
Support/Info.plist
scripts/build-app.sh
Sources/UnderlayCore/
  Models/CalendarModels.swift        CalendarEvent, EventDateTime, Attendee, ConferenceData, CalendarListEntry, ColorDefinition
  Models/GoogleJSON.swift            JSONDecoder.google / JSONEncoder.google (RFC 3339 with and without fractional seconds)
  Models/EventBody.swift             EventBody (write payload), SendUpdates, RecurrenceScope
  Models/EventDraft.swift            Editor model ⇄ CalendarEvent ⇄ EventBody
  Models/SimpleRepeat.swift          RRULE ⇄ None/Daily/Weekly/Monthly/Yearly
  Models/HexColor.swift              "#a4bdfc" → RGB
  Layout/WeekGeometry.swift          Week start, day list, visible DateInterval
  Layout/EventLayout.swift           Timed column packing and all-day row packing
  Layout/DragMath.swift              Pixel offset → snapped dates; SeriesShift
  OAuth/PKCE.swift                   Verifier, challenge, state
  OAuth/OAuthClientConfig.swift      Parse, import (0600) and load the client JSON
  OAuth/OAuthURLs.swift              Consent URL and token request bodies
  OAuth/RefreshTokenStore.swift      Protocol plus the Keychain implementation
  OAuth/AuthSession.swift            Actor: access token cache, refresh, invalid_grant → signed out
  OAuth/LoopbackServer.swift         NWListener that catches ?code=&state=
  OAuth/SignInFlow.swift             Orchestrates loopback → browser → exchange
  API/HTTPTransport.swift            Protocol plus the URLSession conformance
  API/CalendarRequests.swift         Pure URLRequest builders for each endpoint
  API/GoogleCalendarClient.swift     CalendarService impl: auth header, 401 retry, paging, error parsing
  API/CalendarService.swift          Protocol consumed by the store
  Store/CalendarStore.swift          @MainActor @Observable store: sync, polling, optimistic writes
  App/OverlayVisibility.swift        Hidden/Desktop/Front state, next, effective opacity
  App/AppSettings.swift              UserDefaults-backed settings, frame validation
  Demo/DemoCalendarService.swift     In-memory fixtures for --demo
Sources/Underlay/
  main.swift, AppDelegate.swift
  Window/OverlayPanel.swift, Window/OverlayController.swift, Window/HotKey.swift
  Menu/MenuBarController.swift
  Views/WeekView.swift, Views/TimeGridView.swift, Views/AllDayRowView.swift, Views/EventBlockView.swift,
  Views/EventDetailView.swift, Views/EventEditorView.swift, Views/SignInView.swift,
  Views/CalendarsView.swift, Views/SettingsView.swift, Views/ErrorBannerView.swift
  Views/AuxWindows.swift             Opens editor, Calendars… and Settings… in floating NSPanels
Tests/UnderlayCoreTests/
  one file per Core source file under test, plus Support/FakeTransport.swift and Support/Fixtures.swift
```

Tests use Swift Testing. Fixture time zone is `America/New_York` with `Calendar(identifier: .gregorian)` and `firstWeekday = 1` (Sunday) unless a test says otherwise. Run everything with `swift test`, or one suite with `swift test --filter <SuiteName>`.

---

### Task 1: Package scaffold and Google event models

**Files:**
- Create: `Package.swift`, `Sources/UnderlayCore/Models/CalendarModels.swift`, `Sources/UnderlayCore/Models/GoogleJSON.swift`, `Sources/Underlay/main.swift` (a one-line placeholder, `import UnderlayCore; print("Underlay")`, so the target builds; Task 11 replaces it), `Tests/UnderlayCoreTests/CalendarModelsTests.swift`, `Tests/UnderlayCoreTests/Support/Fixtures.swift`
- Modify: `.gitignore` (append `build/`, `client_secret*.json`, `.swiftpm/`)

**Interfaces:**
- Produces:
  - `public struct EventDateTime: Codable, Equatable, Sendable { public var dateTime: Date?; public var date: String?; public var timeZone: String? }`, with `var isAllDay: Bool` and `func resolvedDate(in calendar: Calendar) -> Date` (an all-day `date` resolves to that day's start of day in `calendar.timeZone`).
  - `public enum ResponseStatus: String, Codable, Sendable { case needsAction, declined, tentative, accepted }`
  - `public struct Attendee: Codable, Equatable, Sendable { email: String; displayName: String?; responseStatus: ResponseStatus?; isSelf: Bool? /* JSON "self" */; organizer: Bool?; resource: Bool? }`
  - `public struct ConferenceData: Codable, Equatable, Sendable`, with nested `createRequest: CreateRequest?` (`requestId`, `conferenceSolutionKey.type`) and `entryPoints: [EntryPoint]?` (`entryPointType`, `uri`).
  - `public struct CalendarEvent: Codable, Equatable, Identifiable, Sendable`, with fields `id, status, summary, description, location, colorId, start, end, recurrence: [String]?, recurringEventId, originalStartTime: EventDateTime?, attendees, organizer: Organizer? (email, isSelf), guestsCanModify: Bool?, conferenceData, hangoutLink, htmlLink`. It also has `public var calendarID: String = ""`, which is **excluded from CodingKeys**. Computed: `isAllDay`, `isCancelled` (`status == "cancelled"`), `selfAttendee: Attendee?`, `myResponse: ResponseStatus?`, `meetURL: URL?` (`hangoutLink`, else the first `entryPoints` with `entryPointType == "video"`), `displayTitle` (`summary` if non-empty, else `"(No title)"`), `isOrganizer` (`organizer?.isSelf ?? true`).
  - `public struct CalendarListEntry: Codable, Equatable, Identifiable, Sendable { id, summary, summaryOverride?, backgroundColor?, foregroundColor?, accessRole: String, primary: Bool? }`, with `isWritable` (accessRole is `owner` or `writer`) and `displayName` (`summaryOverride ?? summary`).
  - `public struct ColorDefinition: Codable, Equatable, Sendable { background: String; foreground: String }` and `public struct ColorsResponse: Decodable { event: [String: ColorDefinition] }`.
  - `extension JSONDecoder { static var google: JSONDecoder }` and `extension JSONEncoder { static var google: JSONEncoder }`. Decoding accepts `2026-12-11T10:00:00-05:00`, `2026-12-11T15:00:00Z` and `2026-12-11T15:00:00.000Z`. Encoding writes `dateTime` with the numeric offset of the **system** time zone (not Z), so it matches the `timeZone` that is sent alongside it.
  - `func CalendarEvent.canEdit(on calendar: CalendarListEntry?) -> Bool`. It is false if the calendar is missing or not writable, or if `!isOrganizer && guestsCanModify != true`.

- [ ] **Step 1: Create `Package.swift`.** Targets: `UnderlayCore` (library), `Underlay` (executable, depends on `UnderlayCore`), `UnderlayCoreTests` (depends on `UnderlayCore`). Set `platforms: [.macOS(.v14)]` and `swiftLanguageModes: [.v6]`. Append the three `.gitignore` lines.

- [ ] **Step 2: Write the failing tests** in `CalendarModelsTests.swift`. Put the JSON fixtures in `Fixtures.swift` as string constants that copy real Google response shapes.

```swift
@Test func decodesTimedEventWithMeetAndAttendees() throws {
    let e = try JSONDecoder.google.decode(CalendarEvent.self, from: Fixtures.timedMeetEvent)
    #expect(e.start.dateTime == iso("2026-12-11T15:00:00Z"))
    #expect(e.start.timeZone == "America/New_York")
    #expect(!e.isAllDay)
    #expect(e.meetURL == URL(string: "https://meet.google.com/abc-defg-hij"))
    #expect(e.attendees?.count == 2)
    #expect(e.myResponse == .needsAction)           // attendee with "self": true
    #expect(e.isOrganizer == false)                 // organizer.self absent → organizer is someone else
}
@Test func decodesAllDayEvent() throws {
    let e = try JSONDecoder.google.decode(CalendarEvent.self, from: Fixtures.allDayEvent) // start.date 2026-12-11, end.date 2026-12-12
    #expect(e.isAllDay)
    #expect(e.start.resolvedDate(in: .nyc) == nycDate(2026, 12, 11, 0, 0))
}
@Test func decodesRecurringInstanceAndCancelled() throws {
    let e = try JSONDecoder.google.decode(CalendarEvent.self, from: Fixtures.recurringInstance)
    #expect(e.recurringEventId == "series123")
    #expect(e.originalStartTime?.dateTime != nil)
    let c = try JSONDecoder.google.decode(CalendarEvent.self, from: Fixtures.cancelledInstance)
    #expect(c.isCancelled)
}
@Test func decodesFractionalSecondsTimestamps() throws { /* "2026-12-11T15:00:00.000Z" decodes to same Date */ }
@Test func calendarIDIsNotEncoded() throws {
    var e = try JSONDecoder.google.decode(CalendarEvent.self, from: Fixtures.allDayEvent)
    e.calendarID = "primary"
    let json = String(decoding: try JSONEncoder.google.encode(e), as: UTF8.self)
    #expect(!json.contains("calendarID"))
}
@Test func emptySummaryShowsNoTitle() { /* summary nil and "" → "(No title)" */ }
@Test func canEditRules() {
    // writable calendar + organizer → true; reader calendar → false;
    // attendee (organizer.self false) + guestsCanModify nil → false; + guestsCanModify true → true
}
```

`Fixtures.swift` also defines `Calendar.nyc` (gregorian, America/New_York, firstWeekday 1), `iso(_:)` and `nycDate(y,m,d,h,min)`. Later tasks reuse them.

- [ ] **Step 3: Run the tests to see them fail.** Run `swift test --filter CalendarModelsTests`. Expected: a build failure, because the types are undefined.

- [ ] **Step 4: Implement the models and `GoogleJSON.swift`** using the interfaces above. Decode dates with a custom strategy that tries `ISO8601DateFormatter` with `.withFractionalSeconds` and then without it.

- [ ] **Step 5: Run the tests to see them pass.** Run `swift test --filter CalendarModelsTests`. Expected: all pass. Also run `swift build`, which must succeed for both targets.

- [ ] **Step 6: Commit.**
```bash
git add Package.swift .gitignore Sources Tests
git commit -m "feat(core): package scaffold and Google Calendar event models"
```

---

### Task 2: Recurrence mapping, write payload and editor draft

**Files:**
- Create: `Sources/UnderlayCore/Models/SimpleRepeat.swift`, `Sources/UnderlayCore/Models/EventBody.swift`, `Sources/UnderlayCore/Models/EventDraft.swift`, `Sources/UnderlayCore/Models/HexColor.swift`, and the tests `SimpleRepeatTests.swift`, `EventDraftTests.swift`, `HexColorTests.swift`

**Interfaces:**
- Consumes: the Task 1 models and `JSONEncoder.google`.
- Produces:
  - `public enum SimpleRepeat: String, CaseIterable, Sendable { case none, daily, weekly, monthly, yearly }`, with:
    - `init?(recurrence: [String]?)`. It returns `.none` for nil or `[]`, the matching case for exactly one entry equal to `RRULE:FREQ=DAILY|WEEKLY|MONTHLY|YEARLY`, and **nil (complex)** for anything else (`INTERVAL`, `BYDAY`, `COUNT`, `UNTIL`, `EXDATE`/`RDATE` lines, or more than one line).
    - `var recurrence: [String]` (`[]` for `.none`).
  - `public enum SendUpdates: String, Sendable { case all, none }` and `public enum RecurrenceScope: Sendable { case thisEvent, allEvents }`.
  - `public struct EventBody: Encodable, Equatable, Sendable`, with all fields optional: `summary, description, location, start: EventDateTime?, end: EventDateTime?, recurrence: [String]?, attendees: [Attendee]?, conferenceData: ConferenceData?`, plus `removeConference: Bool = false`. Nil fields are omitted when encoded. When `removeConference` is true, the encoder writes `"conferenceData": null` explicitly, which needs a custom `encode(to:)`, and `removeConference` itself is never encoded.
  - `public static func EventDateTime.timed(_ date: Date, timeZone: TimeZone) -> EventDateTime` and `.allDay(_ day: Date, calendar: Calendar) -> EventDateTime` (formats `yyyy-MM-dd` in `calendar.timeZone`).
  - `public struct EventDraft: Equatable, Sendable { title, calendarID, isAllDay, start: Date, end: Date, repeatRule: SimpleRepeat? /* nil = complex, left unchanged */, location, notes, guests: [String], addMeet: Bool, hasExistingMeet: Bool }`, with:
    - `static func new(start: Date, calendarID: String) -> EventDraft`, which gives a one-hour duration with `repeatRule .none`.
    - `init(event: CalendarEvent, calendar: Calendar)`. For an all-day event, `end` holds the **last included day** (the exclusive end minus one day).
    - `func body(original: CalendarEvent?, calendar: Calendar, requestID: () -> String) -> EventBody`
    - `func validationError() -> String?`, which returns `"End must be after start"` or `"Invalid guest email: <x>"`.
  - `public func hexToRGB(_ hex: String) -> (r: Double, g: Double, b: Double)?`

- [ ] **Step 1: Write the failing tests.**

```swift
// SimpleRepeatTests
@Test(arguments: [
  (nil as [String]?, SimpleRepeat.none), ([], .none),
  (["RRULE:FREQ=DAILY"], .daily), (["RRULE:FREQ=WEEKLY"], .weekly),
  (["RRULE:FREQ=MONTHLY"], .monthly), (["RRULE:FREQ=YEARLY"], .yearly)])
func mapsSimpleRules(input: [String]?, expected: SimpleRepeat) { #expect(SimpleRepeat(recurrence: input) == expected) }
@Test(arguments: [["RRULE:FREQ=WEEKLY;BYDAY=MO,WE"], ["RRULE:FREQ=DAILY;COUNT=5"],
                  ["RRULE:FREQ=WEEKLY;INTERVAL=2"], ["RRULE:FREQ=DAILY", "EXDATE:20261212T150000Z"]])
func complexRulesAreNil(input: [String]) { #expect(SimpleRepeat(recurrence: input) == nil) }
@Test func roundTrip() { for r in SimpleRepeat.allCases { #expect(SimpleRepeat(recurrence: r.recurrence) == r) } }

// EventDraftTests (system time zone forced to America/New_York via the passed Calendar/TimeZone)
@Test func newTimedDraftBody() {
    var d = EventDraft.new(start: nycDate(2026,12,11,10,0), calendarID: "primary")
    d.title = "Standup"; d.guests = ["a@x.com"]; d.addMeet = true
    let b = d.body(original: nil, calendar: .nyc, requestID: { "req-1" })
    #expect(b.start == EventDateTime(dateTime: nycDate(2026,12,11,10,0), date: nil, timeZone: "America/New_York"))
    #expect(b.end?.dateTime == nycDate(2026,12,11,11,0))
    #expect(b.attendees?.map(\.email) == ["a@x.com"])
    #expect(b.conferenceData?.createRequest?.requestId == "req-1")
    #expect(b.conferenceData?.createRequest?.conferenceSolutionKey.type == "hangoutsMeet")
    #expect(b.recurrence == [])
}
@Test func allDayDraftUsesExclusiveEndDate() {
    // isAllDay, start Dec 11, end (last included day) Dec 13 → start.date "2026-12-11", end.date "2026-12-14", no dateTime/timeZone
}
@Test func draftFromAllDayEventShowsInclusiveEnd() { /* end.date 2026-12-12 → draft.end is Dec 11 */ }
@Test func complexRecurrenceIsLeftUnchanged() { /* event with BYDAY rule → draft.repeatRule == nil → body.recurrence == nil */ }
@Test func existingGuestsKeepTheirStatus() {
    // original attendees [a accepted, b declined]; draft.guests ["a@x.com","c@x.com"] → body attendees: a (accepted kept), c (no status)
}
@Test func removingAllGuestsSendsEmptyArray() { /* original had guests, draft.guests [] → attendees == [] (not nil) */ }
@Test func existingMeetIsNotRecreated() { /* hasExistingMeet true, addMeet true → conferenceData == nil, removeConference false */ }
@Test func turningOffExistingMeetSendsNull() {
    // hasExistingMeet true, addMeet false → body.removeConference; encoded JSON contains "\"conferenceData\":null"
}
@Test func noMeetNoConferenceKey() { /* hasExistingMeet false, addMeet false → encoded JSON has no "conferenceData" key */ }
@Test func guestsAreTrimmedLowercasedDeduped() { /* [" A@x.com", "a@x.com"] → ["a@x.com"] */ }
@Test func validation() {
    // end <= start (timed) → "End must be after start"; all-day end == start → nil (one-day event is valid)
    // guest "bob" → "Invalid guest email: bob"
}
@Test func encodedBodyOmitsNilFields() { /* EventBody(start:…, end:…) JSON keys == ["end","start"] */ }

// HexColorTests
@Test func parsesHex() { #expect(hexToRGB("#a4bdfc")! == (164/255, 189/255, 252/255)); #expect(hexToRGB("zz") == nil) }
```

- [ ] **Step 2: Run the tests to see them fail.** Run `swift test --filter "SimpleRepeatTests|EventDraftTests|HexColorTests"`. Expected: a build failure.
- [ ] **Step 3: Implement the four files** using the interfaces above. A guest is valid when it contains exactly one `@` with a non-empty part on each side and a `.` in the domain.
- [ ] **Step 4: Run the tests to see them pass.** Same command. Expected: all pass.
- [ ] **Step 5: Commit.** `git commit -m "feat(core): recurrence mapping, event write body, editor draft"`

---

### Task 3: Week geometry and event layout

**Files:**
- Create: `Sources/UnderlayCore/Layout/WeekGeometry.swift`, `Sources/UnderlayCore/Layout/EventLayout.swift`, and the tests `WeekGeometryTests.swift`, `EventLayoutTests.swift`

**Interfaces:**
- Consumes: `CalendarEvent` and `EventDateTime.resolvedDate(in:)`.
- Produces:
  - `public struct WeekGeometry: Sendable { public let calendar: Calendar }`, with `func weekStart(containing: Date) -> Date` (start of day on `calendar.firstWeekday`), `func days(from weekStart: Date) -> [Date]` (7 start-of-days, built by adding `.day` components, **not** 86 400 s), `func interval(from weekStart: Date) -> DateInterval` (start through the start of day 8), and `func minutesFromMidnight(_ date: Date) -> Int` (wall-clock minutes).
  - `public struct TimedSegment: Equatable, Sendable { eventID: String; dayIndex: Int; start: Date; end: Date /* clipped to the day */; column: Int; columnCount: Int; continuesBefore: Bool; continuesAfter: Bool }`
  - `public func layoutTimed(_ events: [CalendarEvent], weekStart: Date, geometry: WeekGeometry) -> [TimedSegment]`
  - `public struct AllDaySegment: Equatable, Sendable { eventID: String; firstDay: Int; lastDay: Int; row: Int }`
  - `public func layoutAllDay(_ events: [CalendarEvent], weekStart: Date, geometry: WeekGeometry) -> [AllDaySegment]`

**Algorithm (timed), per day:** split each non-all-day event into per-day segments clipped to `[dayStart, nextDayStart)`, and drop zero-length pieces. Sort by start ascending, then by longer duration first. Walk the segments, grouping them into clusters. A segment joins the current cluster if its start is before the cluster's maximum end (so back-to-back events, where end == start, do **not** overlap). Within a cluster, put each segment in the lowest column whose last end ≤ its start, or open a new column. Every segment in a cluster gets `columnCount` = that cluster's column count.

**Algorithm (all-day):** clip each all-day event's `[start.date, end.date)` to the week as day indices `firstDay...lastDay`, where `lastDay` is the exclusive end minus 1. Sort by firstDay, then by longer span first. Assign each to the lowest row with no overlapping day range.

- [ ] **Step 1: Write the failing tests.**

```swift
@Test func weekStartsOnLocaleFirstWeekday() {
    let sun = WeekGeometry(calendar: .nyc)                                  // firstWeekday 1
    #expect(sun.weekStart(containing: nycDate(2026,12,11,15,0)) == nycDate(2026,12,6,0,0))
    var mon = Calendar.nyc; mon.firstWeekday = 2
    #expect(WeekGeometry(calendar: mon).weekStart(containing: nycDate(2026,12,11,15,0)) == nycDate(2026,12,7,0,0))
}
@Test func dstWeekHasSevenMidnights() {
    let g = WeekGeometry(calendar: .nyc)
    let days = g.days(from: nycDate(2026,11,1,0,0))                        // DST ends 2026-11-01
    #expect(days.map { g.minutesFromMidnight($0) } == Array(repeating: 0, count: 7))
    #expect(days[1] == nycDate(2026,11,2,0,0))
}
@Test func overlappingEventsShareColumns() {
    // A 9:00–10:00, B 9:30–11:00, C 10:00–10:30 on Dec 11 → A col0, B col1, C col0, all columnCount 2
}
@Test func backToBackEventsDoNotOverlap() { /* 9–10, 10–11 → both column 0, columnCount 1 */ }
@Test func separateClustersHaveIndependentColumnCounts() { /* {9–10, 9–10} count 2; {14–15} count 1 */ }
@Test func eventCrossingMidnightSplitsAcrossDays() {
    // 22:00 Dec 11 – 02:00 Dec 12 → two segments: day 5 22:00–24:00 continuesAfter, day 6 00:00–02:00 continuesBefore
}
@Test func eventsOutsideWeekAreDropped() {}
@Test func oneDayAllDayEventOccupiesOneColumn() { /* date 2026-12-11 → 2026-12-12 → firstDay 5, lastDay 5, row 0 */ }
@Test func multiDayAllDayEventsStackInRows() {
    // X Dec 7–10 (exclusive), Y Dec 9–12, Z Dec 11–12 → X row0 (1...3), Y row1 (3...5), Z row0 (5...5)
}
@Test func allDayEventClippedToWeek() { /* Dec 3–Dec 9 exclusive → firstDay 0, lastDay 2 */ }
```

- [ ] **Step 2: Run the tests to see them fail.** Run `swift test --filter "WeekGeometryTests|EventLayoutTests"`.
- [ ] **Step 3: Implement** using the interfaces and algorithms above.
- [ ] **Step 4: Run the tests to see them pass.** Same command.
- [ ] **Step 5: Commit.** `git commit -m "feat(core): week geometry and overlap/all-day layout"`

---

### Task 4: Drag math and series shift

**Files:**
- Create: `Sources/UnderlayCore/Layout/DragMath.swift` and `Tests/UnderlayCoreTests/DragMathTests.swift`

**Interfaces:**
- Consumes: `WeekGeometry`.
- Produces:
  - `public enum DragMath`, with constants `snapMinutes = 15`, `minimumMinutes = 15`, `clickSlop: CGFloat = 4`, `resizeZone: CGFloat = 6`. Its functions:
    - `static func isClick(_ translation: CGSize) -> Bool` (`hypot < 4`)
    - `static func dayOffset(dx: CGFloat, columnWidth: CGFloat) -> Int` (rounded)
    - `static func movedTimed(start: Date, end: Date, translation: CGSize, columnWidth: CGFloat, hourHeight: CGFloat, geometry: WeekGeometry) -> (start: Date, end: Date)`. Shift the start by `dayOffset` calendar days, then by `dy / hourHeight * 60` minutes. **Snap the resulting wall-clock start to the nearest 15-minute grid line** (snap the absolute time, not the delta). Then keep the original duration.
    - `static func resizedEnd(start: Date, end: Date, dy: CGFloat, hourHeight: CGFloat, geometry: WeekGeometry) -> Date`. Add the minutes, snap to the grid, then clamp to `≥ start + 15 min`.
    - `static func movedAllDay(start: Date, endExclusive: Date, dayOffset: Int, geometry: WeekGeometry) -> (start: Date, endExclusive: Date)`
  - `public struct SeriesShift: Equatable, Sendable { days: Int; minutes: Int }`, with:
    - `static func between(old: Date, new: Date, geometry: WeekGeometry) -> SeriesShift`, where `days` is the difference in calendar days between the start-of-days and `minutes` is the difference in wall-clock minutes from midnight.
    - `func apply(to: Date, geometry: WeekGeometry) -> Date`, which adds days and then minutes as calendar components.

- [ ] **Step 1: Write the failing tests.** Use `hourHeight 48` and `columnWidth 100` unless stated otherwise.

```swift
@Test func smallTranslationIsClick() { #expect(DragMath.isClick(CGSize(width: 2, height: 3))); #expect(!DragMath.isClick(CGSize(width: 3, height: 3))) }
@Test func verticalMoveSnapsTo15() {
    // 10:00–11:00, dy = 20pt (=25 min) → 10:30–11:30 (nearest grid line to 10:25 is 10:30)
}
@Test func offGridStartSnapsToGrid() { /* 10:10–10:40, dy 0, dx 0 → 10:15–10:45 */ }
@Test func horizontalMoveChangesDayKeepsTime() { /* dx 210 → +2 days, same wall-clock times */ }
@Test func moveAcrossDSTKeepsWallClock() {
    // Sat Oct 31 2026 10:00–11:00 dragged +1 day → Sun Nov 1 10:00–11:00 (local), duration still 60 min
}
@Test func resizeSnapsAndClampsMinimum() {
    // 10:00–11:00, dy +30pt (=37.5 min → 11:37:30, a tie) → end 11:45 (ties round up)
    // 10:00–11:00, dy −200pt → end 10:15 (clamped to 15-minute minimum)
}
@Test func allDayMoveShiftsBothDates() { /* Dec 11–Dec 12 excl, +3 → Dec 14–Dec 15 */ }
@Test func seriesShiftAcrossDST() {
    // instance moved Mon Nov 2 09:00 → Tue Nov 3 10:30 ⇒ SeriesShift(days: 1, minutes: 90)
    // applied to master start Mon Oct 5 09:00 (EDT) ⇒ Tue Oct 6 10:30 (EDT), wall clock preserved
}
@Test func seriesShiftBackwardsOverMidnight() { /* Tue 00:30 → Mon 23:30 ⇒ days -1, minutes +1380; applying gives Mon 23:30 */ }
```

Snap rule (this pins the resize test): round to the nearest multiple of 15 minutes of wall-clock minutes from midnight, with **ties rounding up**. So 11:37:30 becomes 11:45. Compute in seconds-from-midnight to keep sub-minute drag precision.

- [ ] **Step 2: Run the tests to see them fail.** Run `swift test --filter DragMathTests`.
- [ ] **Step 3: Implement `DragMath` and `SeriesShift`.**
- [ ] **Step 4: Run the tests to see them pass.**
- [ ] **Step 5: Commit.** `git commit -m "feat(core): drag move/resize math and DST-safe series shift"`

---

### Task 5: OAuth primitives and client config

**Files:**
- Create: `Sources/UnderlayCore/OAuth/PKCE.swift`, `OAuthClientConfig.swift`, `OAuthURLs.swift`, and the tests `PKCETests.swift`, `OAuthClientConfigTests.swift`, `OAuthURLsTests.swift`

**Interfaces:**
- Produces:
  - `public enum PKCE`, with `static func makeVerifier() -> String` (32 random bytes as base64url with no padding, which is 43 chars), `static func challenge(for verifier: String) -> String` (SHA-256 then base64url, via CryptoKit) and `static func makeState() -> String` (32 random bytes as base64url).
  - `public struct OAuthClientConfig: Codable, Equatable, Sendable { clientID, clientSecret, authURI: URL, tokenURI: URL }`, decoded from the `installed` key (`client_id`, `client_secret`, `auth_uri`, `token_uri`).
  - `public enum ClientConfigError: Error, Equatable { case notDesktopClient, malformed }`. It throws `notDesktopClient` when the JSON has `web` but not `installed`.
  - `public enum ClientConfigStore`, with:
    - `static var defaultDirectory: URL` (`~/Library/Application Support/Underlay`)
    - `static func importConfig(from source: URL, into dir: URL) throws -> OAuthClientConfig`. It validates first, creates `dir` if needed, writes `client_secret.json` atomically and sets POSIX permissions to `0o600`.
    - `static func load(from dir: URL) throws -> OAuthClientConfig?`, which returns nil if the file is missing.
  - `public enum OAuthURLs`, with `static let scope = "https://www.googleapis.com/auth/calendar"`, plus:
    - `static func authorizationURL(config:redirectURI:challenge:state:) -> URL`
    - `static func codeExchangeRequest(config:code:redirectURI:verifier:) -> URLRequest`
    - `static func refreshRequest(config:refreshToken:) -> URLRequest`

- [ ] **Step 1: Write the failing tests.**

```swift
@Test func challengeMatchesRFC7636Vector() {
    #expect(PKCE.challenge(for: "dBjftJeZ4CVP-mJ92K9qp9zIm_ycbG3hQXgu_7zH-v8") == "E9Melhoa2OwvFrEMTJguCHaoeK1t8URWbuGJSstw-cM")
}
@Test func verifierAndStateAreBase64URLAndUnique() {
    let v = PKCE.makeVerifier(); #expect(v.count == 43); #expect(v.allSatisfy { $0.isLetter || $0.isNumber || $0 == "-" || $0 == "_" })
    #expect(PKCE.makeState() != PKCE.makeState())
}
@Test func authorizationURLHasAllParameters() {
    // query items exactly: client_id, redirect_uri=http://127.0.0.1:5555, response_type=code,
    // scope=https://www.googleapis.com/auth/calendar, code_challenge, code_challenge_method=S256,
    // state, access_type=offline, prompt=consent ; host from config.authURI
}
@Test func codeExchangeIsFormEncodedPOST() {
    // method POST, Content-Type application/x-www-form-urlencoded, url == tokenURI,
    // body fields: code, client_id, client_secret, redirect_uri, grant_type=authorization_code, code_verifier
    // a code containing "/" and "+" is percent-encoded in the body
}
@Test func refreshRequestFields() { /* grant_type=refresh_token, refresh_token, client_id, client_secret */ }
@Test func parsesInstalledConfig() throws {}
@Test func rejectsWebClient() { #expect(throws: ClientConfigError.notDesktopClient) { try OAuthClientConfig.parse(Fixtures.webClientJSON) } }
@Test func importWritesFileWith0600() throws {
    // temp dir; import; attributes[.posixPermissions] == 0o600; load(from:) == returned config
}
@Test func loadReturnsNilWhenMissing() throws {}
```

(`OAuthClientConfig.parse(_ data: Data) throws -> OAuthClientConfig` is a public helper that `importConfig` uses.)

- [ ] **Step 2: Run the tests to see them fail.** Run `swift test --filter "PKCETests|OAuthClientConfigTests|OAuthURLsTests"`.
- [ ] **Step 3: Implement.** Form-encode with an allowed set of `alphanumerics` plus `-._~` only.
- [ ] **Step 4: Run the tests to see them pass.**
- [ ] **Step 5: Commit.** `git commit -m "feat(core): PKCE, OAuth URLs, client config import with 0600"`

---

### Task 6: Token storage, auth session, loopback server and sign-in flow

**Files:**
- Create: `Sources/UnderlayCore/API/HTTPTransport.swift`, `Sources/UnderlayCore/OAuth/RefreshTokenStore.swift`, `AuthSession.swift`, `LoopbackServer.swift`, `SignInFlow.swift`, and the tests `Support/FakeTransport.swift`, `AuthSessionTests.swift`, `KeychainStoreTests.swift`, `LoopbackServerTests.swift`, `SignInFlowTests.swift`

**Interfaces:**
- Consumes: the Task 5 `OAuthURLs`, `OAuthClientConfig` and `PKCE`.
- Produces:
  - `public protocol HTTPTransport: Sendable { func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) }`, with `extension URLSession: HTTPTransport`.
  - Test support: `final class FakeTransport: HTTPTransport`. It holds a lock-protected FIFO of `(status: Int, body: Data)` responses or a handler `(URLRequest) -> (Int, Data)`, and records `requests: [URLRequest]`.
  - `public protocol RefreshTokenStore: Sendable { func load() throws -> String?; func save(_ token: String) throws; func delete() throws }`, implemented by:
    - `public struct KeychainRefreshTokenStore: RefreshTokenStore`, with `init(service: String = "local.underlay.google-oauth", account: String = "refresh-token")`. It uses `kSecClassGenericPassword`. `save` updates the item if it exists and adds it otherwise.
    - `public final class InMemoryRefreshTokenStore: RefreshTokenStore`, which is public so the demo and tests can use it.
  - `public enum AuthError: Error, Equatable { case signedOut, invalidGrant, http(Int, String) }`
  - `public actor AuthSession`, with:
    - `init(config: OAuthClientConfig, store: RefreshTokenStore, transport: HTTPTransport, now: @Sendable @escaping () -> Date = Date.init)`
    - `var isSignedIn: Bool` (true when a refresh token is stored)
    - `func completeSignIn(code: String, redirectURI: String, verifier: String) async throws`, which exchanges the code, saves the refresh token and caches the access token
    - `func accessToken(forceRefresh: Bool = false) async throws -> String`. It refreshes when there is no cached token, when the cached token expires within 60 s, or when `forceRefresh` is set. Concurrent callers share **one** in-flight refresh `Task`. On an `invalid_grant` response it deletes the stored token and throws `.invalidGrant`.
    - `func signOut() throws`
  - `public enum LoopbackError: Error, Equatable { case stateMismatch, denied(String), timedOut }`
  - `public final class LoopbackServer: Sendable`, with:
    - `static func start() async throws -> LoopbackServer`, which binds `127.0.0.1`, port any, and refuses non-loopback connections
    - `var redirectURI: String`, which is `"http://127.0.0.1:\(port)"`
    - `func waitForCode(expectedState: String, timeout: Duration = .seconds(300)) async throws -> String`. It parses the first `GET` request line, ignores other paths (answering them with 404 and continuing to wait), and responds 200 `text/html` with a page saying "Signed in to Underlay. You can close this tab." on success or "Sign-in failed: <reason>" on error. It then stops the listener.
  - `public struct SignInFlow`, with `static func run(session: AuthSession, config: OAuthClientConfig, openURL: @Sendable (URL) async -> Void) async throws`, which goes start server → make verifier and state → `openURL(authURL)` → `waitForCode` → `session.completeSignIn`.

- [ ] **Step 1: Write the failing tests.**

```swift
// AuthSessionTests  (InMemoryRefreshTokenStore + FakeTransport + controllable clock)
@Test func completeSignInStoresRefreshToken() async throws {
    // transport returns {"access_token":"A1","expires_in":3599,"refresh_token":"R1","token_type":"Bearer"}
    // → store.load() == "R1"; accessToken() == "A1" with no further request
}
@Test func refreshesWhenExpiringWithin60s() async throws { /* advance clock 3550s → next accessToken() POSTs grant_type=refresh_token, returns "A2" */ }
@Test func refreshKeepsOldRefreshTokenWhenNoneReturned() async throws {}
@Test func concurrentCallersShareOneRefresh() async throws { /* 5 concurrent accessToken() → transport.requests.count == 1 */ }
@Test func invalidGrantSignsOut() async throws {
    // refresh returns 400 {"error":"invalid_grant"} → throws AuthError.invalidGrant; store.load() == nil; isSignedIn == false
}
@Test func noRefreshTokenThrowsSignedOut() async {}

// KeychainStoreTests (real login keychain, unique service, cleaned up)
@Test func keychainRoundTrip() throws {
    let s = KeychainRefreshTokenStore(service: "local.underlay.tests.\(UUID())")
    defer { try? s.delete() }
    #expect(try s.load() == nil); try s.save("r1"); try s.save("r2"); #expect(try s.load() == "r2"); try s.delete(); #expect(try s.load() == nil)
}

// LoopbackServerTests (real URLSession against the server)
@Test func returnsCodeOnMatchingState() async throws {
    let server = try await LoopbackServer.start()
    async let code = server.waitForCode(expectedState: "s1")
    let (data, resp) = try await URLSession.shared.data(from: URL(string: server.redirectURI + "/?code=abc%2F1&state=s1")!)
    #expect((resp as! HTTPURLResponse).statusCode == 200); #expect(String(decoding: data, as: UTF8.self).contains("You can close this tab"))
    #expect(try await code == "abc/1")
}
@Test func ignoresFaviconThenAcceptsCode() async throws {}
@Test func stateMismatchThrows() async throws {}
@Test func accessDeniedThrows() async throws { /* ?error=access_denied&state=s1 → LoopbackError.denied("access_denied") */ }
@Test func timesOut() async throws { /* timeout .milliseconds(200) → .timedOut */ }

// SignInFlowTests
@Test func endToEndWithFakeBrowser() async throws {
    // openURL closure: parse redirect_uri + state from the auth URL, then GET redirect_uri?code=C&state=<state>
    // FakeTransport returns token JSON; assert the exchange body carried code=C and a code_verifier whose challenge == the URL's code_challenge
}
```

- [ ] **Step 2: Run the tests to see them fail.** Run `swift test --filter "AuthSessionTests|KeychainStoreTests|LoopbackServerTests|SignInFlowTests"`.
- [ ] **Step 3: Implement.** In `LoopbackServer`, set the `NWListener` parameters with `requiredLocalEndpoint = .hostPort(host: "127.0.0.1", port: .any)`, and read the port once the state is `.ready`. Read until `\r\n\r\n`, then use `URLComponents` on the request target to parse the query. Bridge the listener callbacks to async with a `CheckedContinuation` guarded so it resumes exactly once.
- [ ] **Step 4: Run the tests to see them pass.** If macOS shows a Keychain prompt for the test runner the first time, allow it.
- [ ] **Step 5: Commit.** `git commit -m "feat(core): auth session with keychain refresh token, loopback server, sign-in flow"`

---

### Task 7: Calendar API request builders

**Files:**
- Create: `Sources/UnderlayCore/API/CalendarRequests.swift` and `Tests/UnderlayCoreTests/CalendarRequestsTests.swift`

**Interfaces:**
- Consumes: `EventBody`, `SendUpdates` and `JSONEncoder.google`.
- Produces: `public struct CalendarRequests: Sendable { public var baseURL = URL(string: "https://www.googleapis.com/calendar/v3")! }`. Every method returns a `URLRequest` without an auth header:
  - `calendarList(pageToken: String?)`, a GET to `/users/me/calendarList` (plus `pageToken`)
  - `colors()`, a GET to `/colors`
  - `listEvents(calendarID:in: DateInterval, pageToken: String?)`, a GET to `/calendars/{id}/events` with `singleEvents=true`, `orderBy=startTime`, `maxResults=250`, `timeMin`, `timeMax` (UTC `Z` form, `2026-12-06T05:00:00Z`) and `pageToken`
  - `getEvent(calendarID:eventID:)`, a GET
  - `insertEvent(calendarID:body:sendUpdates:)`, a POST to `/calendars/{id}/events?conferenceDataVersion=1&sendUpdates=…` with a JSON body
  - `patchEvent(calendarID:eventID:body:sendUpdates:)`, a PATCH to `/calendars/{id}/events/{eventId}` with the same query and a JSON body
  - `deleteEvent(calendarID:eventID:sendUpdates:)`, a DELETE with `?sendUpdates=…`
  - Path segments are percent-encoded with `urlPathAllowed` minus `/ ? # %` (Review Focus 1).

- [ ] **Step 1: Write the failing tests.** Each test checks the method, the percent-encoded path, the query items as a set, and the body JSON where there is one.

```swift
@Test func listEventsQuery() {
    let r = CalendarRequests().listEvents(calendarID: "primary", in: DateInterval(start: nycDate(2026,12,6,0,0), end: nycDate(2026,12,13,0,0)), pageToken: "p2")
    #expect(r.httpMethod == "GET"); #expect(r.url!.path() == "/calendar/v3/calendars/primary/events")
    #expect(queryDict(r) == ["singleEvents":"true","orderBy":"startTime","maxResults":"250",
        "timeMin":"2026-12-06T05:00:00Z","timeMax":"2026-12-13T05:00:00Z","pageToken":"p2"])
}
@Test func calendarIDWithHashIsEncoded() {
    let r = CalendarRequests().listEvents(calendarID: "en.usa#holiday@group.v.calendar.google.com", in: anyWeek, pageToken: nil)
    #expect(r.url!.absoluteString.contains("/calendars/en.usa%23holiday@group.v.calendar.google.com/events?"))
}
@Test func insertHasConferenceVersionAndSendUpdates() { /* POST, query {conferenceDataVersion:1, sendUpdates:all}, Content-Type application/json, body decodes to the EventBody */ }
@Test func patchPathAndQuery() { /* PATCH /calendars/primary/events/ev1 , sendUpdates none */ }
@Test func deleteHasSendUpdatesOnly() {}
@Test func calendarListAndColors() {}
```

- [ ] **Step 2: Run the tests to see them fail.** Run `swift test --filter CalendarRequestsTests`.
- [ ] **Step 3: Implement.**
- [ ] **Step 4: Run the tests to see them pass.**
- [ ] **Step 5: Commit.** `git commit -m "feat(core): Google Calendar request builders"`

---

### Task 8: Calendar client (CalendarService)

**Files:**
- Create: `Sources/UnderlayCore/API/CalendarService.swift`, `Sources/UnderlayCore/API/GoogleCalendarClient.swift` and `Tests/UnderlayCoreTests/GoogleCalendarClientTests.swift`

**Interfaces:**
- Consumes: `AuthSession.accessToken(forceRefresh:)`, `CalendarRequests`, `HTTPTransport` and the models.
- Produces:
```swift
public protocol CalendarService: Sendable {
    func calendars() async throws -> [CalendarListEntry]
    func eventColors() async throws -> [String: ColorDefinition]
    func events(calendarID: String, in range: DateInterval) async throws -> [CalendarEvent]   // calendarID stamped on each
    func event(calendarID: String, eventID: String) async throws -> CalendarEvent
    func insert(_ body: EventBody, calendarID: String, sendUpdates: SendUpdates) async throws -> CalendarEvent
    func patch(eventID: String, calendarID: String, body: EventBody, sendUpdates: SendUpdates) async throws -> CalendarEvent
    func delete(eventID: String, calendarID: String, sendUpdates: SendUpdates) async throws
}
public enum GoogleAPIError: Error, Equatable { case http(status: Int, message: String) }  // message from {"error":{"message":…}}, else HTTPURLResponse.localizedString
public final class GoogleCalendarClient: CalendarService { init(auth: AuthSession, transport: HTTPTransport, requests: CalendarRequests = .init()) }
```
`events(...)` and `calendars()` follow `nextPageToken` until it is absent. `delete` treats both 204 and 410 (already gone) as success.

- [ ] **Step 1: Write the failing tests** using `FakeTransport` and an `AuthSession` pre-seeded with a token. For seeding, add `AuthSession.init(..., seededAccessToken: String, expiresAt: Date)` as an `internal` test hook and use `@testable import`.

```swift
@Test func addsBearerHeader() async throws {}
@Test func retriesOnceAfter401WithForcedRefresh() async throws {
    // responses: 401, token-refresh 200 {"access_token":"A2",...}, 200 events → returns events; last request Authorization == "Bearer A2"
}
@Test func secondConsecutive401Throws() async throws { /* → GoogleAPIError.http(status: 401, …) */ }
@Test func followsPagination() async throws { /* page1 nextPageToken "p2", page2 none → 3 events total, each calendarID == "primary" */ }
@Test func surfacesGoogleErrorMessage() async throws {
    // 403 {"error":{"code":403,"message":"You need to have writer access to this calendar."}} → .http(403, that message)
}
@Test func deleteTreats410AsSuccess() async throws {}
@Test func invalidGrantPropagatesAsAuthError() async throws {}
```

- [ ] **Step 2: Run the tests to see them fail.** Run `swift test --filter GoogleCalendarClientTests`.
- [ ] **Step 3: Implement.**
- [ ] **Step 4: Run the tests to see them pass.**
- [ ] **Step 5: Commit.** `git commit -m "feat(core): Google Calendar client with 401 retry, paging, error messages"`

---

### Task 9: CalendarStore (sync, polling, optimistic writes) and demo service

**Files:**
- Create: `Sources/UnderlayCore/Store/CalendarStore.swift`, `Sources/UnderlayCore/Demo/DemoCalendarService.swift`, and the tests `CalendarStoreTests.swift`, `Support/FakeCalendarService.swift`

**Interfaces:**
- Consumes: `CalendarService`, `WeekGeometry`, `EventDraft`, `DragMath`, `SeriesShift`, `RecurrenceScope` and `SendUpdates`.
- Produces: `@MainActor @Observable public final class CalendarStore`, with:
  - `init(service: CalendarService, geometry: WeekGeometry, now: @escaping () -> Date = Date.init, pollInterval: Duration = .seconds(60))`
  - read-only state: `calendars: [CalendarListEntry]`, `eventColors: [String: ColorDefinition]`, `events: [CalendarEvent]`, `weekStart: Date`, `isLoading: Bool`, `banner: String?`
  - `var hiddenCalendarIDs: Set<String>`, settable, which the app persists
  - `var visibleEvents: [CalendarEvent]`, which excludes cancelled events and hidden calendars
  - `func calendar(for event: CalendarEvent) -> CalendarListEntry?`, `func colorHex(for event: CalendarEvent) -> String` (the event's `colorId` background if set, else the calendar's `backgroundColor`, else `"#4285f4"`) and `func canEdit(_ event: CalendarEvent) -> Bool`
  - `func refresh() async`. It fetches the calendars and colors, then the events for every calendar concurrently in a `TaskGroup`, and swaps them all in at once. A **generation counter** discards the result if `weekStart` changed, or a newer refresh started, while it was in flight. A refresh that throws `AuthError.invalidGrant` or `.signedOut` calls `onSignedOut`. Any other error sets `banner` and keeps the existing events.
  - `func showNextWeek()`, `showPreviousWeek()` and `showToday()`, which set `weekStart` and trigger a refresh
  - `func startPolling()` and `stopPolling()`. Polling is a single `Task` loop of refresh then `Task.sleep(for: pollInterval)`. Calling it twice does not create a second loop.
  - `var onSignedOut: (() -> Void)?`
  - `func dismissBanner()`
  - Writes, each **optimistic, with a per-event rollback**:
    - `create(_ draft: EventDraft, sendUpdates: SendUpdates) async`. It inserts a placeholder with id `"local-<UUID>"` and replaces it with the server's event on success.
    - `update(_ event: CalendarEvent, with draft: EventDraft, scope: RecurrenceScope, sendUpdates: SendUpdates) async`. `.allEvents` targets `event.recurringEventId` and refreshes on success.
    - `delete(_ event: CalendarEvent, scope: RecurrenceScope, sendUpdates: SendUpdates) async`. `.allEvents` locally removes every instance with the same `recurringEventId`.
    - `respond(to event: CalendarEvent, with status: ResponseStatus) async`. It patches the full `attendees` array with the self entry changed, using `sendUpdates .all`.
    - `move(_ event: CalendarEvent, toStart: Date, end: Date, scope: RecurrenceScope, sendUpdates: SendUpdates) async`. A timed event sends `EventDateTime.timed` and an all-day event sends `.allDay`. For `.allEvents`, it calls `service.event` for the master, computes `SeriesShift.between(old: event start, new: toStart)`, applies the shift to the master's start and end, patches the master, then refreshes.
  - The rollback rule: snapshot only the events the write touched, keyed by id. On failure, restore those ids (re-inserting removed ones and removing the placeholder) and set `banner` to `"Couldn't save to Google: <message>. Showing what Google has."`. A refresh that completed in between is **not** overwritten for other events.
- `public actor DemoCalendarService: CalendarService`, with `init(now: Date, geometry: WeekGeometry)`. It returns 3 calendars (one read-only, colored `#7986cb`, `#33b679`, `#f6bf26`) and a week of fixtures relative to `now`: two overlapping events, one 22:00–01:00 event, a 3-day all-day event, a one-day all-day event, an event with Meet and two guests (self `needsAction`), a declined event, and a recurring instance. Writes mutate its in-memory list and return the result.

- [ ] **Step 1: Write the failing tests.** `FakeCalendarService` is an actor with scripted results per method, `failNext: GoogleAPIError?` and `gate: AsyncStream` hooks, so a test can hold a call open.

```swift
@Test func refreshSwapsInAllCalendarsAtOnce() async {}
@Test func hiddenCalendarsAndCancelledEventsAreNotVisible() async {}
@Test func staleWeekResultIsDiscarded() async {
    // gate events() for week A; call showNextWeek() (week B) before releasing; release A → events contain only week B's
}
@Test func createIsOptimisticThenReplaced() async {
    // gate insert; after create starts, visibleEvents contains a "local-" event; release → id == server id, no "local-" left
}
@Test func failedCreateRemovesPlaceholderAndShowsBanner() async {
    // failNext = .http(403, "Forbidden") → no "local-" event; banner == "Couldn't save to Google: Forbidden. Showing what Google has."
}
@Test func failedMoveRestoresOnlyThatEvent() async {
    // events X, Y. gate patch for X move; meanwhile refresh returns Y retitled "Y2"; patch fails → X back at original time, Y still "Y2"
}
@Test func failedDeleteReinserts() async {}
@Test func deleteAllEventsRemovesEveryInstanceLocally() async {}
@Test func respondPatchesFullAttendeeListWithSelfChanged() async {
    // patch body attendees == original with self.responseStatus .accepted; sendUpdates == .all
}
@Test func moveAllEventsShiftsMaster() async {
    // instance Mon 09:00 moved to Tue 10:30; master start Oct 5 09:00 → patch eventID == recurringEventId, start == Oct 6 10:30
}
@Test func updateAllEventsTargetsSeries() async {}
@Test func invalidGrantDuringRefreshCallsOnSignedOut() async {}
@Test func pollingRefreshesOnIntervalAndStops() async {
    // pollInterval .milliseconds(50); start; wait ~170ms → ≥3 calendars() calls; stop; wait → count unchanged
}
@Test func demoServiceProducesOverlapsAndAllDay() async throws {
    // layoutTimed over demo events has some columnCount 2; layoutAllDay non-empty
}
```

- [ ] **Step 2: Run the tests to see them fail.** Run `swift test --filter CalendarStoreTests`.
- [ ] **Step 3: Implement `CalendarStore` and `DemoCalendarService`.**
- [ ] **Step 4: Run the tests to see them pass.** Then run the full `swift test`. Expected: every suite passes.
- [ ] **Step 5: Commit.** `git commit -m "feat(core): CalendarStore with polling, optimistic writes, rollback; demo service"`

---

### Task 10: App settings and visibility state (Core)

**Files:**
- Create: `Sources/UnderlayCore/App/OverlayVisibility.swift`, `Sources/UnderlayCore/App/AppSettings.swift`, and the tests `OverlayVisibilityTests.swift`, `AppSettingsTests.swift`

**Interfaces:**
- Produces:
  - `public enum OverlayVisibility: String, CaseIterable, Sendable { case hidden, desktop, front }`, with `var next: OverlayVisibility` (hidden → desktop → front → hidden), `func effectiveOpacity(userOpacity: Double) -> Double` (front: `max(u, 0.95)`, otherwise `u`) and `var pollsNetwork: Bool` (false only for hidden).
  - `public final class AppSettings`, with `init(defaults: UserDefaults = .standard)` and the properties `opacity: Double` (default 0.85, clamped 0.3...1.0), `visibility: OverlayVisibility` (default `.desktop`), `panelFrame: CGRect?` (stored as 4 doubles) and `hiddenCalendarIDs: Set<String>`.
  - `public func resolvePanelFrame(saved: CGRect?, visibleFrame: CGRect) -> CGRect`. It returns `saved` only if it is at least 300×200 **and** at least 80% of its area intersects `visibleFrame`. Otherwise it returns `visibleFrame.insetBy(dx: 40, dy: 40)` (Review Focus 5).

- [ ] **Step 1: Write the failing tests.**

```swift
@Test func cycleOrder() { #expect(OverlayVisibility.hidden.next == .desktop); #expect(OverlayVisibility.desktop.next == .front); #expect(OverlayVisibility.front.next == .hidden) }
@Test func frontOpacityFloor() { #expect(OverlayVisibility.front.effectiveOpacity(userOpacity: 0.6) == 0.95); #expect(OverlayVisibility.front.effectiveOpacity(userOpacity: 0.98) == 0.98); #expect(OverlayVisibility.desktop.effectiveOpacity(userOpacity: 0.6) == 0.6) }
@Test func defaults() { let s = AppSettings(defaults: freshSuite()); #expect(s.opacity == 0.85); #expect(s.visibility == .desktop); #expect(s.panelFrame == nil) }
@Test func persistsAcrossInstances() {}
@Test func defaultFrameIsInset40() { #expect(resolvePanelFrame(saved: nil, visibleFrame: CGRect(x: 0, y: 0, width: 1512, height: 944)) == CGRect(x: 40, y: 40, width: 1432, height: 864)) }
@Test func offscreenSavedFrameFallsBack() { /* saved at x 3000 (old external monitor) → default */ }
@Test func tinySavedFrameFallsBack() {}
@Test func validSavedFrameIsKept() {}
```

- [ ] **Step 2: Run the tests to see them fail.** Run `swift test --filter "OverlayVisibilityTests|AppSettingsTests"`.
- [ ] **Step 3: Implement.**
- [ ] **Step 4: Run the tests to see them pass.**
- [ ] **Step 5: Commit.** `git commit -m "feat(core): visibility state machine, settings, panel frame validation"`

---

### Task 11: App shell: overlay panel, hotkey, menu bar and app bundle

**Files:**
- Create: `Sources/Underlay/main.swift` (replacing the stub), `AppDelegate.swift`, `Window/OverlayPanel.swift`, `Window/OverlayController.swift`, `Window/HotKey.swift`, `Menu/MenuBarController.swift`, `Views/WeekView.swift` (a placeholder that shows the week range text only), `Support/Info.plist`, `scripts/build-app.sh`

**Interfaces:**
- Consumes: `AppSettings`, `OverlayVisibility`, `resolvePanelFrame`, `CalendarStore`, `DemoCalendarService` and `WeekGeometry`.
- Produces (used by Tasks 12–15):
  - `@MainActor final class OverlayController`, with `init(settings: AppSettings, store: CalendarStore, rootView: AnyView)`, `var visibility: OverlayVisibility { get set }` (applying it orders the panel and sets its level, opacity and polling), `func cycle()`, `func setOpacity(_:)` and `func refreshNow()`.
  - `@MainActor final class AuxWindows`, with `func show(id: String, title: String, size: CGSize, content: some View)` (one floating `NSPanel` per id, reused, `.floating` level, titled and closable; it calls `NSApp.activate()`) and `func close(id:)`. The editor, Calendars… and Settings… use it in later tasks, so they are never hidden behind other windows.
  - `@MainActor final class HotKey`, with `init(keyCode: UInt32 = UInt32(kVK_ANSI_K), modifiers: UInt32 = UInt32(cmdKey | optionKey), handler: @escaping () -> Void)`, which uses Carbon `RegisterEventHotKey` and `InstallEventHandler`.

**Behavior to implement:**
- `main.swift`: create `NSApplication.shared`, `setActivationPolicy(.accessory)`, attach `AppDelegate` and `run()`. `--demo` in `CommandLine.arguments` picks `DemoCalendarService` and skips sign-in.
- `OverlayPanel: NSPanel`, with `styleMask [.borderless, .nonactivatingPanel, .resizable]`, `isOpaque = false`, `backgroundColor = .clear`, `hasShadow = false`, `collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]` and `canBecomeKey = true`. It overrides `cancelOperation(_:)` to call a closure (Esc). Its content is `NSVisualEffectView(material: .hudWindow, blendingMode: .behindWindow, state: .active)`, corner radius 12, with an `NSHostingView` on top. Opacity is applied as `alphaValue`. Minimum size is 700×400.
- Levels: Desktop is `NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopIconWindow)) + 1)` with `orderFront` and no key. Front is `.floating` with `makeKeyAndOrderFront` and `NSApp.activate()`. Hidden is `orderOut` plus `store.stopPolling()`. Desktop and Front call `store.startPolling()`. Entering Front also calls `refresh()`. Esc in Front sets Desktop.
- The frame comes from `resolvePanelFrame(saved: settings.panelFrame, visibleFrame: NSScreen.main!.visibleFrame)`. It is saved on `windowDidMove` and `windowDidEndLiveResize`. It is re-validated on `NSApplication.didChangeScreenParametersNotification`.
- `NSWorkspace.didWakeNotification` triggers `refresh()` when not hidden.
- The menu bar is an `NSStatusItem` with the SF Symbol `calendar`. Its items, in order: `Hidden`, `Desktop`, `Front` (the current state is checked, and the item for the next state in the cycle shows ⌥⌘K as its shortcut hint), a separator, `Refresh` (⌘R), `Calendars…`, `Settings…`, a separator, `Sign In…` or `Sign Out` (whichever applies; hidden in demo), a separator, `Quit Underlay` (⌘Q). In this task, Calendars…, Settings… and Sign In… open empty placeholder `AuxWindows`.
- `Support/Info.plist`: `CFBundleIdentifier local.underlay.Underlay`, `CFBundleExecutable Underlay`, `CFBundleName Underlay`, `CFBundlePackageType APPL`, `CFBundleShortVersionString 0.1.0`, `CFBundleVersion 1`, `LSMinimumSystemVersion 14.0`, `LSUIElement true`.
- `scripts/build-app.sh` (`set -euo pipefail`): `swift build -c release --product Underlay`, then recreate `build/Underlay.app/Contents/{MacOS,Resources}`, copy the binary and `Info.plist`, then run `codesign --force --sign - build/Underlay.app` and print the path.

- [ ] **Step 1: Implement the files above.** This is AppKit glue. The logic it relies on was tested in Task 10.
- [ ] **Step 2: Build.** Run `swift build && ./scripts/build-app.sh`. Expected: `build/Underlay.app` exists, and `codesign -dv build/Underlay.app` reports `Signature=adhoc`.
- [ ] **Step 3: Manual check (demo).** Run `build/Underlay.app/Contents/MacOS/Underlay --demo`. Expected:
  - A translucent panel appears, inset 40 pt, over the wallpaper and **under** Finder and Safari windows. No Dock icon, and a menu bar icon is present.
  - ⌥⌘K cycles Hidden → Desktop → Front → Hidden. In Front the panel covers other windows. Esc returns it to Desktop.
  - Switching Spaces keeps the panel on every Space. It does not appear in ⌘Tab or as a window in Mission Control.
  - Moving and resizing the panel, then quitting and relaunching, restores the frame and visibility state.
- [ ] **Step 4: Commit.** `git commit -m "feat(app): desktop-level overlay panel, visibility cycle hotkey, menu bar, app bundle script"`

---

### Task 12: Week view rendering

**Files:**
- Create or replace: `Sources/Underlay/Views/WeekView.swift`, `TimeGridView.swift`, `AllDayRowView.swift`, `EventBlockView.swift`, `ErrorBannerView.swift`

**Interfaces:**
- Consumes: `CalendarStore` (`visibleEvents`, `weekStart`, `colorHex(for:)`, `banner`, the week navigation methods), `layoutTimed`, `layoutAllDay`, `WeekGeometry` and `hexToRGB`.
- Produces: `struct WeekView: View { @Bindable var store: CalendarStore; var actions: WeekActions }`, where `struct WeekActions { var openDetail: (CalendarEvent, CGRect) -> Void; var newEvent: (Date?) -> Void /* nil = blank editor from "+" */; var commitDrag: (CalendarEvent, Date, Date) -> Void }`. Tasks 13–15 fill these in. Here they are no-ops.

**Rendering rules (from the spec):**
- The header has ‹, Today and › buttons, a date range label (`Dec 6 – 12, 2026`), a "+" button, and a drag-handle area on the left that calls `window.performDrag(with:)`.
- Seven day columns start on the locale's first weekday (`WeekGeometry(calendar: .autoupdatingCurrent)`). The weekday and date labels highlight today's column.
- The all-day row shows `AllDaySegment` rows, each 20 pt tall.
- Below it, a `ScrollView` holds a 24-hour grid with `hourHeight = 48` and a 44 pt time gutter. It scrolls to hour 7 on appear (`ScrollViewReader`, id `"hour-7"`).
- Event blocks use frames from `TimedSegment`: `x = column/columnCount × dayWidth`, `width = dayWidth/columnCount − 2`, and a minimum height of 18 pt. The fill is the event color at 85% alpha. Text is the title and a time range, in the calendar's `foregroundColor` (white if there is none).
- A declined event (`myResponse == .declined`) draws at 0.45 opacity. A `needsAction` event gets a dashed 1.5 pt outline instead of the fill.
- The now-line is a red 1 pt line with a dot, inside `TimelineView(.periodic(from: .now, by: 60))`, and only in today's column.
- `ErrorBannerView` shows `store.banner` across the top with a ✕ that calls `dismissBanner()`.
- No animation runs continuously. The now-line TimelineView is the only periodic redraw.

- [ ] **Step 1: Implement the views.**
- [ ] **Step 2: Build and screenshot in demo mode.** Run `./scripts/build-app.sh && build/Underlay.app/Contents/MacOS/Underlay --demo`, then `screencapture -x /tmp/underlay-week.png`. Expected: overlapping demo events side by side, the 22:00–01:00 event split across two days, the multi-day all-day bar spanning 3 columns, the declined event dimmed, the needsAction event dashed, and the now-line in today's column.
- [ ] **Step 3: Check CPU use.** Run `top -l 2 -pid $(pgrep -x Underlay) -stats cpu`. Expected: under 1% when idle.
- [ ] **Step 4: Commit.** `git commit -m "feat(app): translucent week view with overlap layout, all-day row, now-line"`

---

### Task 13: Event detail popover: RSVP, Join and Delete

**Files:**
- Create: `Sources/Underlay/Views/EventDetailView.swift`
- Modify: `Views/WeekView.swift` (`openDetail` presents a `.popover` anchored to the block)

**Interfaces:**
- Consumes: `CalendarStore.respond(to:with:)`, `delete(_:scope:sendUpdates:)`, `canEdit(_:)` and `calendar(for:)`. `WeekActions.newEvent` is unused here. The Edit button calls a closure `onEdit: (CalendarEvent) -> Void`, which Task 14 connects.

**Content:** the title; the time (`Fri, Dec 11 · 10:00 – 11:00 AM`, or `All day` for all-day events); the calendar name with its color dot; the location; the description (plain text, with links detected); a **Join Google Meet** button when `meetURL` is set (`NSWorkspace.shared.open`); guests with a status icon each (✓ accepted, ✕ declined, ? tentative, … needsAction); **Yes / No / Maybe** buttons when `selfAttendee != nil`, with the current status shown as selected; and **Edit** and **Delete** (disabled when `!canEdit`).

**The delete prompts:**
1. A recurring instance asks with a confirmation dialog: "Delete recurring event", with the buttons "This event", "All events" and "Cancel".
2. An event that has guests and that the user organizes asks with an alert: "Send cancellation emails to guests?", with the buttons "Send", "Don't send" and "Cancel".

Cancel at either step aborts.

- [ ] **Step 1: Implement.**
- [ ] **Step 2: Manual check in `--demo`.** Expected: clicking the Meet event shows the Join button and 2 guests. RSVP Yes changes the dashed outline to a solid fill. Deleting the recurring instance asks for the scope, and "All events" removes all of its instances.
- [ ] **Step 3: Commit.** `git commit -m "feat(app): event detail popover with RSVP, Meet join, delete with scope prompts"`

---

### Task 14: Event editor

**Files:**
- Create: `Sources/Underlay/Views/EventEditorView.swift`
- Modify: `AppDelegate.swift` (the `WeekActions.newEvent` and detail `onEdit` closures open the editor through `AuxWindows`, id `"editor"`, size 460×560)

**Interfaces:**
- Consumes: `EventDraft` (`new`, `init(event:calendar:)`, `validationError()`), `SimpleRepeat`, and `CalendarStore.create` and `update`. The calendar picker lists `store.calendars.filter(\.isWritable)`. Clicking an empty slot passes the slot's hour, which is rounded down to the hour.

**Fields:** title; the calendar picker; an all-day toggle; start and end (`DatePicker`, showing date only when all-day); repeat (None/Daily/Weekly/Monthly/Yearly; when `repeatRule == nil` it shows the raw RRULE as read-only text, "Custom repeat (edit in Google Calendar)"); location; description (`TextEditor`); guests (a token field: commit on Return or comma, each token with a ✕); and the "Add Google Meet video conferencing" toggle (starts on when `hasExistingMeet`; turning it off removes the link on save).

**Save:**
1. Show `validationError()` inline and stop if it returns one.
2. When editing a recurring instance, ask "This event" or "All events" (Cancel aborts).
3. If there are guests, ask "Send invitations/updates to guests?" with "Send" (`.all`), "Don't send" (`.none`) and Cancel. With no guests, use `.none` without asking.
4. Call the store and close the window. The optimistic update is already visible.

- [ ] **Step 1: Implement.**
- [ ] **Step 2: Manual check in `--demo`.** Expected: clicking an empty 3 pm slot opens the editor with 3:00–4:00. Saving a titled event shows it immediately. The "+" button opens a blank editor. Editing the recurring instance asks for the scope. An event with a guest asks the Send question. A complex-RRULE fixture shows the read-only repeat text (add one to the demo fixtures if needed).
- [ ] **Step 3: Commit.** `git commit -m "feat(app): event editor with guests, Meet, repeat, scope and send-updates prompts"`

---

### Task 15: Drag to move and resize

**Files:**
- Modify: `Sources/Underlay/Views/EventBlockView.swift`, `TimeGridView.swift`, `AllDayRowView.swift`; `AppDelegate.swift` (the `commitDrag` closure)

**Interfaces:**
- Consumes: the `DragMath` functions and constants, `CalendarStore.canEdit` and `CalendarStore.move(_:toStart:end:scope:sendUpdates:)`.

**Behavior:**
- One `DragGesture(minimumDistance: 0, coordinateSpace: .named("week"))` per block.
  - If the start location is within the block's bottom `DragMath.resizeZone` (6 pt) and the event is timed, it is a **resize**. Otherwise it is a **move**.
  - On `.onEnded`, `DragMath.isClick(translation)` opens the detail popover instead.
  - Non-editable events only accept the click.
- While dragging, the original block stays in place at 0.4 opacity. A ghost block draws at the computed new position with a label showing the new time range. The ghost is recomputed with `movedTimed`, `resizedEnd` or `movedAllDay` on each `.onChanged`.
- Timed events move vertically and across day columns. All-day events move horizontally within the all-day row. A drag from one region into the other is ignored: the event returns to where it was.
- Releasing commits through `commitDrag`. A recurring instance first asks for the scope, then an event with guests asks the Send question (the same dialogs as Task 14). Cancel at either step leaves the event where it was. The store's optimistic update moves it otherwise.
- A ghost dragged before the first or past the last visible day clamps to day 0 or 6.

- [ ] **Step 1: Implement.**
- [ ] **Step 2: Manual check in `--demo`.** Expected: a vertical drag snaps in 15-minute steps. A horizontal drag moves days and keeps the time. A bottom-edge drag resizes and cannot go below 15 minutes. A plain click still opens the popover. A read-only-calendar event does not drag. Dropping the recurring instance asks for the scope, and Cancel snaps it back.
- [ ] **Step 3: Commit.** `git commit -m "feat(app): drag to move and resize events with snapping and ghost preview"`

---

### Task 16: Sign-in, Calendars and Settings windows, and the end-to-end check

**Files:**
- Create: `Sources/Underlay/Views/SignInView.swift`, `CalendarsView.swift`, `SettingsView.swift`
- Modify: `AppDelegate.swift`, `Menu/MenuBarController.swift`

**Interfaces:**
- Consumes: `ClientConfigStore.importConfig` and `load`, `ClientConfigError`, `AuthSession`, `KeychainRefreshTokenStore`, `SignInFlow.run`, `GoogleCalendarClient`, the `CalendarStore` (`hiddenCalendarIDs`, `onSignedOut`, `refresh`) and `AppSettings`.

**Behavior:**
- **Startup (not demo):**
  - With no client config, the panel shows `SignInView` in its "Choose your Google OAuth client file" state, with a **Choose client_secret JSON…** button (`NSOpenPanel` filtered to `.json`), which calls `importConfig`. A `notDesktopClient` error shows "This is a Web client. Create a Desktop app client in Google Cloud Console."
  - With a config but no refresh token, the panel shows **Sign in with Google**, which calls `SignInFlow.run` with `openURL = NSWorkspace.shared.open` and shows "Waiting for browser…". `LoopbackError` messages show inline with a Try Again button.
  - Once signed in, it builds `GoogleCalendarClient` and the store, and shows `WeekView`.
- `store.onSignedOut` returns to the "Sign in with Google" state. Menu **Sign Out** calls `auth.signOut()` and does the same.
- **Calendars…**: a list of `store.calendars`, each with its color dot, name and a toggle bound to `hiddenCalendarIDs`. Changes persist to `AppSettings.hiddenCalendarIDs`.
- **Settings…**: an opacity slider (30–100%, live through `OverlayController.setOpacity`), a "Launch at login" toggle using `SMAppService.mainApp.register()` and `unregister()`, and a note: "Launch at login works best when Underlay.app is in /Applications." Errors from `register()` are shown inline.

- [ ] **Step 1: Implement.**
- [ ] **Step 2: Run the full test suite.** Run `swift test`. Expected: all suites pass.
- [ ] **Step 3: End-to-end manual check against the real account.** First do the one-time Google Cloud setup in the spec's "User setup" section. Then run `./scripts/build-app.sh && open build/Underlay.app` and check:
  - Choosing the downloaded JSON works, and `ls -l ~/Library/Application\ Support/Underlay/client_secret.json` shows `-rw-------`. `git status` does not list it.
  - Sign-in opens the browser; after "Advanced → Go to Underlay (unsafe)" and approval, the tab says you can close it and the week loads in Google colors. Holiday calendars load too (Review Focus 1).
  - Creating an event with a guest (a second address you own) and Meet: the guest receives an invitation and the event shows a Meet link on calendar.google.com.
  - An edit made on the phone or web appears within about 60 s. Hiding the overlay stops network activity (`nettop -p Underlay` is quiet).
  - RSVP on an invited event: the status shows on the web, and the organizer (use a second account you own) gets the "Accepted" email. Other guests must **not** get an email.
  - Turning off Meet on an event that has it: the link disappears on the web.
  - Drag-move and resize persist (check the web after a refresh).
  - Delete works. A forced failure (edit an event on a read-only calendar through the editor, if reachable, or turn off Wi-Fi and move an event) shows the banner and snaps the event back.
  - After a rebuild, macOS may ask to let the new ad-hoc-signed binary use the Keychain item. Click **Always Allow**. This is expected for an unsigned app.
  - The overlay is above the wallpaper and below windows on every Space, and the ⌥⌘K cycle works.
- [ ] **Step 4: Commit.** `git commit -m "feat(app): Google sign-in flow, calendars toggle, settings with launch at login"`

---

## Spec Coverage Map

| Spec item | Task |
|---|---|
| Package layout, build script, LSUIElement, ad-hoc sign | 1, 11 |
| Menu bar menu, ⌥⌘K three-state cycle, Esc, remembered state | 10, 11 |
| Panel level, Spaces, ⌘Tab exclusion, visual effect, opacity, movable/resizable frame | 10, 11 |
| Week view, first weekday, today, all-day row, 7am scroll, now-line | 3, 12 |
| Colors (colorId, calendar color), overlap packing, declined dim, needsAction dashed | 3, 9, 12 |
| Detail popover, Meet Join, guests, RSVP, Edit/Delete | 13 |
| Drag move/resize, snapping, min length, click slop, ghost, scope/send prompts, non-editable | 4, 9, 15 |
| Editor fields, writable-calendar picker, complex RRULE read-only, sendUpdates, scope | 2, 14 |
| OAuth loopback + PKCE + state, Keychain, refresh on expiry/401, invalid_grant → signed out | 5, 6, 8 |
| Client JSON import 0600, never committed | 1, 5, 16 |
| Endpoints, Meet createRequest, attendees, RSVP patch | 7, 8, 9 |
| 60 s sync, navigation, wake and front refresh, concurrent fetch, all at once, paused when hidden | 9, 11 |
| Optimistic writes, rollback, error banner | 9, 12 |
| Time zones, RFC 3339 + timeZone, all-day exclusive end | 1, 2 |
| `--demo` | 9, 11 |
| Calendars on/off toggle, Settings (opacity, launch at login) | 16 |

---

## After this plan: the additions

Design (approved 2026-12-12): `../specs/2026-12-12-underlay-additions-design.md`. Each part gets its own task plan in
this folder.

- [x] Part 1: window and modes — `2026-12-12-window-and-modes.md`
- [x] Part 1b: Google Tasks in the calendar — `2026-12-12-google-tasks.md`
- [x] Part 2: panel switching, settings window, custom shortcuts, appearance — `2026-12-12-panels-and-settings.md`

Parts 3–6 and 6b–6d are built in parallel, one agent and git worktree each, then merged.

- [x] Part 3: Apps panel
- [x] Part 4: Terminal panel
- [x] Part 5: Claude panel (chat and Claude Code sessions)
- [x] Part 6: VS Code panel
- [x] Part 6b: Notes panel, with General and Coding lists (file format: `docs/notes-format.md`)
- [x] Part 6c: Spotify panel (the app's scripting first, then the Web API, lyrics from LRCLIB)
- [x] Part 6d: graphing calculator panel

After the merge, in this order. Parts 8 and 9 are built in parallel, one agent and git worktree each, alongside Part 7.

- [x] Part 7: Underlay's own notifications: feed and Mac alerts, switches per kind; Mac alerts for Calendar and Messages start on — `2026-12-12-notifications.md`
- [x] Part 8: Journal panel (one local file per day, beside that day's calendar)
- [x] Part 9: Photos panel (viewer for the Photos library)
- [x] Part 9b: seasonal decorations on the panel tabs — `2026-12-13-seasonal-decorations.md`
- [x] Fixes after first use: clicks and typing in all panels, decorations across the screen, a firmer Front
- [x] Part 9c: Clipboard panel (history of what was copied) — `2026-12-13-clipboard.md`
- [x] Part 10a: Messages panel: reading, sending and notifications — `2026-12-13-messages.md`
- [x] Part 10b: the trial of reactions and edits with the user at the Mac, its report, then the controls that it proves
- [x] Part 11: Calls panel, with missed-call notifications — `2026-12-13-calls.md`. Still open: what macOS asks before it dials, with the user at the Mac
- [x] Part 12a: in-app updates, release script and setup guide — `2026-12-13-updates.md`

Asked for on 2026-12-13, in this order, all before the first release:

- [x] Part 13: `code .` in Underlay's terminal opens the folder in the VS Code panel; `code --vscode .` is VS Code itself
- [ ] Part 14 (built; open: the user signs in, which shows whether Google allows it, and the unread number with real mail): Gmail panel: the real Gmail web app in the tab, with an unread badge. First a test whether Google allows signing in there; if
  not, a panel on the Gmail API (read, search, reply, compose, archive, labels, attachments; nothing is sent before Send is pressed)
- [ ] Part 14b (built; open: the same check with a real workspace): Slack panel, the same way: the Slack web app in the tab, with an unread badge
- [x] Part 14c: the Settings window in Front's look (section Settings in the additions design). Before the switcher, which uses the same surface,
  and before the many new panels, whose settings then have it from the start. With it, from the user's first try: Front is frosted again, and the
  decorations stay inside Underlay's window
- [x] Part 14d: "Background shows": the calendar, or the last tab if it is a calm one. Here, because Notes and Spotify can use it at once;
  Weather and the focus timer (Part 16) are marked calm when they are built
- [x] Part 14e: a more stylish Spotify panel that joins in with the season, without Spotify's logo and the "Open Spotify" button. If no other device plays, the
  Mac's Spotify app is started hidden. The panel's glass body and
  season ledge are parts of their own, for the Weather panel (Part 16)
- [x] Part 14f: repeat with its three steps and shuffle beside the wheel of the Spotify panel, and pinned conversations in Messages
- [x] Part 14g: Calls: the app that makes the call goes out of sight once the call is placed; its state, hanging up and muting if macOS allows it. Still to check in a real call: the hiding itself, muting while hidden, phone and audio calls
- [x] Part 15: browser panel with back, forward and an address bar
- [x] Part 15b: tab switcher: a wheel with 8 favorites, and a search palette. Before the many new panels, because the row of
  icons gets too long with them. Gmail and Slack are tabs like any other there. Design approved 2026-12-13: section Tab switcher in `../specs/2026-12-12-underlay-additions-design.md`
- [x] Part 15c (asked for 2026-12-13): (1) sign the builds on this Mac with the self-signed certificate "Underlay Local Signing", so that
  permissions outlast a new build; (2) the ⌥⇥ wheel always opens in the middle of the screen; (3) an event's title
  stays in view while its start is scrolled away; (4) a gear beside the bell opens Settings
- [x] Part 15d (built 2026-12-15 from three recorded calls; answering from Underlay still to be tried on a real call): alerts for incoming calls, with answer and decline if macOS allows it. With FaceTime's alerts off there is nothing to read, so the card needs them on
- [x] Part 16 (done 2026-12-14): more panels: focus timer, Files, Weather, quick capture, GitHub, Habits, screen time, Google Workspace files, News
  (a short list from chosen sources, a few times a day, opens in the browser panel). With the focus timer comes a separate **Focus**
  state (decided 2026-12-13): during its work rounds News, the badges on the tabs and the bell, and all alerts are hidden; they are back in
  the breaks and at the end. Front itself stays as it is
- [x] Part 17 (done 2026-12-14; signing in still to be tried by the user): Claude Duet's web version inside the Claude panel, with a switch
- [x] Part 18 (done 2026-12-14; signing in to Google Maps still to be tried by the user): Google Maps panel, and leave-by notes on events that have a place (travel times from MapKit, opens the route in Google Maps)
- [x] Part 19: a detailed security check, as a skill that can be run again before each release
  - Begun 2026-12-14. Found and fixed: the app had no hardened runtime, so any program could load its code into Underlay and use its Full Disk Access
    (shown on a copy; blocked since). Links in invitations, tasks and Claude's answers could start other programs; one rule, `isSafeLink`, covers them now
  - Looked at without a finding: secrets in the git history, the local servers (127.0.0.1 only), no caches or cookies in Underlay's own requests, what is logged
  - Found and fixed 2026-12-14, second round: a swapped Sparkle file ran with Underlay's permissions, and so did everything Underlay started (shell, Claude, `gh`,
    VS Code's extensions); messages of web pages didn't say whose they are
  - Looked at without a finding: Messages (reading and sending), clipboard, journal, rights of the files on disk, downloads (WebKit marks them, so Gatekeeper looks at them)
  - For the user to decide: the signing key on "Always Allow" or asking once per build
  - Third round, 2026-12-14: calls, contacts and the notes format without a finding. Sparkle 2.11.0, signed list of versions, an update tried on a test app. Waze asks for the
    location by name. The skill is `.claude/skills/security-check`, with `scripts/security-check.sh`; every check in it was seen failing on a copy broken on purpose
- [x] Part 19b (asked for 2026-12-14, from using build 174; comes right after the open security fixes):
  - [x] Focus timer: Skip never counted the round, so it stayed at "Round 1 of 4"
  - [x] Focus timer: a better-looking tab
  - [x] Maps becomes Waze, also for the routes of the leave-by notes. The location works there, if the user allows it once
  - [x] Weather finds the place by itself. The credit stays: Open-Meteo's licence (CC BY 4.0) asks for a link next to the data
  - [x] News: articles open in the tab, with a way back; the choice of sources can always be reached; topics that mix several sources
  - [x] GitHub: the whole website as a second part of the tab, like Claude Duet; a question that fails is asked once more
  - [x] Habits: days that can be told apart (Tu and Th, Sa and Su), a long history, and a look over the design
  - [x] "Support Ending for Intel-based Apps": the app has no Intel-only part; local builds leave the Intel half of Sparkle out as well
  - [x] A pass over the look of all tabs, together, so that they match
- [x] Part 20: an app icon. There is none yet, so macOS shows its placeholder. A few drafts in Underlay's frosted look, and the user picks one. Done 2026-12-14: the user chose A (panes) and asked for much more polish; `scripts/icon.swift` draws it, simpler at 16 and 32 points
  Three drafts since 2026-12-14 in `.superpowers/sdd/panel-batch/icon/sheet.png`, with the program that draws them; the choice is open
- [x] Part 21 (written 2026-12-14, asked for 2026-12-13; read it once more right before the first release): once everything above is built, the README becomes a complete user guide: every tab and how to do everything in it,
  all customizations and settings, every permission and what it is for, and one full list of every hotkey, including the ⌥⇥ tab wheel and the
  ⇧⌥⇥ search palette. Written from the code, not from memory: each shortcut, setting and menu item is looked up there. Right before the first release, so that it ships with it
- [x] Part 21b (asked for 2026-12-14 evening, before the first release): Match wallpaper (light or dark and the glass's colors from the wallpaper
  behind the window), Up Next and Recently Played beside the Spotify player, the user's tab order, the Terminal title, Weather after a called-off
  request, the tab wheel following the pointer beside it, Underlay's icon on its alerts (macOS's stale records of deleted copies)
- [ ] Part 12b: with the user: the first release (MIT license and update key are done)

Later, only after the first public release:

- [ ] Underlay's own assistant (asked for 2026-12-14, after the first release, the user agreed): a small "ask" bar over the tabs that can read
  what the tabs show and act in them on request. Needs a design first: which model and whose API key, what it may read and do in each tab,
  what leaves the Mac, and how the user confirms an action. To be checked against the security check (Part 19).
- [ ] A mascot (asked for 2026-12-14, after the first release): a small drawn character that now and then appears in Front, does something
  short and leaves again. Never over what the user is reading or typing, never in Translucent, still with Reduce Motion, and off in Settings.

- [ ] Add-on store inside Underlay, to share and install (1) themes and decorations: colors, transparency styles, seasonal
  packs; and (2) panels that others build. No shared layouts. Shared panels are other people's code on the user's Mac, so
  they need a review step and limits on what they can reach. Both are to be designed from the findings of the security check (Part 19).
