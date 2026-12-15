# Desktop Calendar Overlay ("Underlay") — Design

Date: 2026-12-11
Status: Approved with changes (drag move/resize in v1; ⌥⌘K three-state cycle)

## Intent

A native macOS app that places a translucent week view of the user's Google Calendar
directly on the desktop: above the animated (Apple Aerial) wallpaper and below normal app windows.
The user can manage their calendar from it without opening a browser: create, edit and delete
events, invite guests, and add Google Meet links. Every change goes to Google right away.
The repo README describes this as the first of several "fun things" for the desktop. The app is
therefore built as an overlay host with the calendar as its first widget, but only the calendar
is built for now.

## Goals

- A week view (7 days, timed grid plus an all-day row) drawn translucent over the live wallpaper and shown on all Spaces.
- Create, edit and delete events, covering title, time, all-day, calendar, location, description,
  guests, a Google Meet link and simple recurrence.
- Invite guests by email, with Google sending the invitations (`sendUpdates`).
- RSVP (Yes/No/Maybe) to events the user was invited to.
- Changes made elsewhere (phone, web) show up within about a minute.
- Show multiple calendars in their Google colors, with a per-calendar on/off toggle.
- Drag events to move them (within and across days) and drag the bottom edge to resize them.

## Non-goals (v1)

- "This and following events" edits on a recurring series. v1 offers "This event" or "All events" only.
- Offline editing, and a disk cache of events.
- Multiple Google accounts, and multiple monitors (v1 uses the main display only).
- Other desktop widgets beyond the calendar.
- Distributing the app to other people, and Google app verification.

## Anti-goals (failure even if it "works")

- It blocks clicks or covers the user's real windows. The overlay must stay behind normal windows unless the user summons it.
- It noticeably slows down the Mac or the animated wallpaper. There is no constant redraw loop; the app polls the network at most once a minute.
- The user's Google tokens are stored in plaintext, or the OAuth client JSON is committed to git.
- It silently loses an edit. A failed write must be shown to the user, and the UI must roll back to what Google actually has.

## Constraints and findings

- macOS 26.6, Xcode 27, Swift 6.4, Apple Silicon. The wallpaper is a system Aerial (`WallpaperAerialsExtension`),
  drawn by macOS below all windows, so a desktop-level window composites over it cleanly.
- **There is no code-signing identity on this Mac.** Google's GoogleSignIn SDK needs the Keychain Sharing
  entitlement, which needs a signing team, so it is ruled out. OAuth is done by hand instead (see below).
- EventKit was rejected because Apple's API makes attendees read-only and has no conference data, so it cannot
  invite guests or add Meet links. The user chose the Google Calendar API.
- Neither xcodegen nor tuist is installed, and an Xcode project is not required.

## Approaches considered

1. **EventKit with the Google account added in System Settings.** No OAuth setup is needed, but it cannot
   invite guests or add Meet links, and changes made elsewhere sync slowly. *Rejected* because invites and
   Meet links are required.
2. **Google Calendar API through Google's SDKs** (GoogleSignIn plus GoogleAPIClientForREST). Google
   maintains them, but they need a signed app with keychain entitlements (unavailable here) and add a lot of
   dependency weight for about eight REST endpoints. *Rejected.*
3. **Google Calendar API with hand-rolled OAuth (loopback + PKCE) and a small URLSession REST client.**
   *(chosen)* It has no third-party dependencies, works unsigned or ad-hoc signed, and is easy to unit-test.
   The cost is roughly 300 lines of OAuth and HTTP code that we own.

## Design

### Packaging

- A Swift Package with no Xcode project:
  - `UnderlayCore` (library): models, OAuth, the Google API client, the sync store, and the week-layout math. All unit-tested.
  - `Underlay` (executable): AppKit window management plus SwiftUI views.
  - `scripts/build-app.sh` builds in release mode and assembles `build/Underlay.app` (an Info.plist with
    `LSUIElement=YES`), then ad-hoc signs it. `open Package.swift` still works for editing in Xcode.
- Minimum macOS 14, built in Swift 6 language mode.
- The app runs from the menu bar. On 2026-12-14, when the user asked why it wasn't in the Dock, it got a Dock icon, on by default; clicking it brings back Translucent. On 2026-12-15 the user asked to be rid of the dot under it without turning anything off, as with Wallspace. macOS draws that dot under every running app in the Dock, so Show in Dock (Settings → General) is now off by default, under a new name so that the old "on" no longer counts. Info.plist still says `LSUIElement`, so with the setting off no icon shows even at launch, and the overlay window can't be hidden by Hide or Hide Others. Opening the app while it runs (from Finder, Launchpad or Spotlight, or the Dock icon) brings back Translucent. When the app has been rebuilt or updated in place, macOS starts a second Underlay instead of reopening the first (seen on 2026-12-15, after the user asked why a click no longer brought Translucent); that second one asks the first to come back as Translucent and quits, so only one Underlay ever runs. A `--demo --snapshot` run is left alone, as the security check takes its pictures beside a running Underlay. The menu offers: the visibility states
  Hidden/Desktop/Front (global hotkey ⌥⌘K cycles them), Refresh, Calendars…, Settings… (opacity, launch at login), Sign In/Out, and Quit.

### Overlay window

- A borderless, non-activating `NSPanel` on the main screen. Its default frame is the screen's visible frame
  inset by 40 pt; the user can move and resize it from a small handle and the frame is remembered.
- Window level `kCGDesktopIconWindowLevel + 1`: above the wallpaper and desktop icons, below every normal window.
  The collection behavior is `canJoinAllSpaces`, `stationary` and `ignoresCycle`, so the overlay never shows up
  in ⌘Tab or Mission Control as a window.
- Background is an `NSVisualEffectView` (`.hudWindow` material, `.behindWindow` blending) with a user opacity
  slider (default 85%), so the Aerial wallpaper stays visible through it.
- **Visibility cycle (⌥⌘K, also in the menu):** three states that cycle in order
  **Hidden → Desktop → Front → Hidden**.
  - *Hidden:* the panel is ordered out, and nothing is drawn or polled (sync pauses).
  - *Desktop:* translucent at desktop level (above wallpaper/icons, below windows), using the user's opacity
    (default 85%). Clickable when uncovered.
  - *Front:* the panel is raised to `.floating` and made key, so it sits above all windows. Opacity is raised to
    max(user opacity, 95%) so it stays readable over busy windows.
  - Esc while in Front drops it back to Desktop (a shortcut, not part of the cycle). Clicking outside does **not**
    change the state.
  - The state is remembered across launches; the app starts in Desktop if no state is saved.

### Week view (SwiftUI)

- A header with ‹ Today › controls and the date range. Seven day columns starting on the locale's first weekday,
  with today highlighted. The all-day row sits on top; below it is a scrollable 24-hour grid that opens at 7am,
  plus a now-line. While the start of an event is scrolled away, its title and time stay at the top of the visible part.
- Events are colored by their own `colorId` if set, otherwise by their calendar's color. Overlapping events share
  their column's width side by side, using a standard greedy column-packing algorithm in `UnderlayCore`. Declined
  events are dimmed, and an event awaiting the user's response gets a dashed outline.
- Clicking an event opens a detail popover with title, time, location, description, Meet "Join" button,
  guests with their RSVP status, and the user's own RSVP buttons, plus Edit and Delete.
- **Drag to move:** dragging an event's body moves it, snapping to 15 minutes. Timed events can be dragged vertically
  and across day columns while keeping their duration. All-day events can be dragged across days within the all-day row.
  Moving between the timed grid and the all-day row is not supported (use the editor for that).
- **Drag to resize:** dragging the bottom edge of a timed event (a 6 pt hit zone) changes its end time, snapping to
  15 minutes, with a minimum length of 15 minutes. Only the bottom edge resizes.
- While dragging, a ghost preview shows the new time label. On release, the change is committed as an optimistic
  `events.patch` of start/end only. A plain click without movement (under 4 pt) still opens the detail popover.
- Dropping a recurring instance or an event that has guests asks the same "This event / All events" and "Send
  updates?" questions as the editor. Cancelling either one moves the event back. "All events" shifts the series
  by the same offset by patching the series master's start and end.
- Events the user can't edit (they're not the organizer and `guestsCanModify` is false, or the calendar is
  read-only) can't be dragged.
- Clicking an empty slot opens the editor pre-filled with that hour and a one-hour duration. A "+" button in the
  header opens a blank editor.

### Event editor (sheet/popover)

- Fields: title, calendar picker (writable calendars only), all-day toggle, start and end, repeat
  (None/Daily/Weekly/Monthly/Yearly as an RRULE), location, description, guests (an email token field), and an
  "Add Google Meet video conferencing" toggle.
- If an existing event has a complex RRULE that the simple picker cannot represent, it is shown read-only and
  left unchanged.
- Saving an event that has guests asks "Send invitations/updates to guests?" with Send and Don't send
  (`sendUpdates=all` or `none`), matching Google's own behavior.
- Editing or deleting a recurring instance asks "This event" or "All events". "This event" targets the instance
  ID; "All events" targets `recurringEventId`.

### Google integration (`UnderlayCore`)

- **OAuth:** a "Desktop app" OAuth client. The app opens the default browser to Google's consent page using
  PKCE (S256) and a random `state`, with redirect `http://127.0.0.1:<random port>`. A tiny `NWListener` HTTP
  server catches the code, shows a "You can close this tab" page, and exchanges the code for tokens. The refresh
  token is stored in the login Keychain (`SecItem`, generic password). The access token stays in memory and is
  refreshed automatically when it expires or a request returns 401. If the refresh fails with `invalid_grant`,
  the app goes back to the signed-out state.
- **Scope:** `https://www.googleapis.com/auth/calendar` (full calendar access). It covers the calendar list,
  colors, and event read/write in one consent.
- **Client config:** on first run the app asks the user to choose the downloaded `client_secret_*.json`, then copies
  it to `~/Library/Application Support/Underlay/` with 0600 permissions. It is never bundled or committed.
- **Endpoints used:** `calendarList.list`, `colors.get`, `events.list` (singleEvents=true, timeMin/timeMax = the
  visible week, paged), `events.insert`, `events.patch`, `events.delete`.
  - Meet: `conferenceData.createRequest` with `conferenceSolutionKey.type = "hangoutsMeet"` and a UUID `requestId`,
    with `conferenceDataVersion=1` on insert and patch.
  - Guests: the `attendees[]` emails, plus the `sendUpdates` parameter.
  - RSVP: patch the `attendees` array with the user's own entry (`self == true`) changed to the new `responseStatus`.
- **Sync:** an `@Observable` `CalendarStore` on the main actor. It refetches the visible week every 60 s, when
  the user navigates, when the Mac wakes, and when the overlay is brought to front. Calendars are fetched
  concurrently and then all results are swapped in at once. (Incremental syncTokens can't be combined with a
  time range, and refetching one week costs only a few requests.)
- **Writes are optimistic.** The UI updates immediately, then the API call runs. On success the event is replaced
  with the server's response. On failure the change is rolled back and an error banner shows Google's message.
- Times are shown in the system time zone. Writes send RFC 3339 `dateTime` plus `timeZone` (the IANA name), or
  `date` for all-day events, whose end date is exclusive.

### Demo mode

`Underlay --demo` runs with fixture events and no network. It is used to check the layout and appearance
(screenshots) without signing in.

### Testing

- Unit tests (`swift test`): PKCE and state generation, building the auth URL, parsing the token response and
  the refresh logic (with a stubbed `URLProtocol`), encoding and decoding events (timed, all-day, Meet, attendees,
  recurring instances), building requests for each endpoint (method, path, query, body), the layout algorithm for
  overlapping events, the drag math (converting a pixel offset to a snapped time, moving across days, the minimum length), the series-offset calculation, the RRULE mapping, and the store's rollback on failure.
- Manual checks: the window sits above the wallpaper and below windows on every Space, the ⌥⌘K cycle goes Hidden → Desktop → Front → Hidden, dragging to move and resize persists to Google,
  and the full sign-in, create (with a guest and Meet), edit, RSVP and delete flow against the real account.

## Left to the builder

The exact file layout, styling details (fonts, corner radii, spacing), the error-banner copy, and how the hotkey is
registered (Carbon `RegisterEventHotKey` is fine).

## User setup (Google Cloud), done once

1. Go to https://console.cloud.google.com, create a project (for example "Underlay").
2. **APIs & Services → Library**, search for "Google Calendar API", and click **Enable**.
3. **Google Auth Platform → Branding** (the consent screen): set the app name and support email. Under **Audience**, choose
   **External** and add your own Gmail address as a **Test user**.
4. **Data Access → Add or remove scopes**: add `https://www.googleapis.com/auth/calendar`.
5. **Audience → Publish app**, which moves it to "In production". Leaving it in "Testing" makes Google expire the sign-in
   every 7 days. Because the app is unverified, Google shows an "app isn't verified" screen when you sign in.
   Click **Advanced → Go to Underlay (unsafe)**. This is expected for a personal app, and no verification is needed
   for fewer than 100 users.
6. **Clients → Create client → Application type: Desktop app**, then **Download JSON**.
7. Launch Underlay, choose the downloaded JSON when asked, then click **Sign in with Google** and approve in the browser.
