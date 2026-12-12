# Underlay additions: design

Status: **draft, waiting for approval.** Request: `2026-12-12-underlay-additions-request.md`.
Builds on: `2026-12-11-desktop-calendar-overlay-design.md`.

## Intent

Underlay grows from a calendar on the desktop into one place to work from: calendar, terminal, messages, VS Code and
Claude, one shortcut away. It should be installable by other people later.

**Anti-goals:** it hides the user's widgets and fails to bring them back; a panel swallows keys the user is typing;
it claims a Messages feature works when it does not; it stores message content or tokens of its own.

## What was checked on this Mac (macOS 26.6), 2026-12-12

| Question | Finding |
|---|---|
| Can widgets be hidden? | Yes. Setting `StageManagerHideWidgets` in `com.apple.WindowManager` removed all 3 widget windows within 0.5 s, and unsetting it brought them back. With Stage Manager off macOS uses `StandardHideWidgets`; that case is not tested. Neither setting is documented for apps. |
| Where are widgets now? | One window layer above the calendar, so they cover it today. |
| Real VS Code locally? | Yes. VS Code ships `code serve-web`. Its license forbids bundling the server with another app. |
| Sending messages | Messages' scripting supports `send` to a person or chat. It has nothing for reactions or edits. |
| Reactions and edits | Messages has the menu commands "Tapback Last Message…" and "Edit Last Message…". Not tried yet. |
| Terminal | SwiftTerm (MIT) is a maintained Swift terminal view. |
| Claude | The user's own `claude` command offers streaming chat and can list, start and attach to sessions. Anthropic's terms do not let an app offer its own Claude.ai login. |
| Updates | Sparkle needs its own update-signing key. Without an Apple Developer ID, macOS has no stable identity for the app, so each update can lose Full Disk Access and Accessibility. |
| Homebrew | Casks in the main repository must pass Gatekeeper, which needs a signed, notarized app. |

## Modes

Renamed from Hidden / Desktop / Front. ⌥⌘K still cycles them in order.

| | Invisible | Translucent | Front |
|---|---|---|---|
| Overlay | gone | calendar, behind all windows | last used panel, above all windows |
| Look | – | see-through, no blur, 10–100% (slider) | fully opaque, ignores the slider |
| Widgets | shown | hidden | hidden |
| Moving | – | locked | by the handle and edges |

- Today's background is the system blur material. It is replaced by a plain tint with the same see-through look.
- The slider fades the whole calendar, text included, as it does today.
- Translucent always shows the calendar. Other panels keep running but are only visible in Front.
- **Widgets:** the user's own values of both settings are saved before the first change and restored on Invisible and on
  quit. After a crash they are restored at the next launch; until then the widgets stay hidden.
- **Position:** on drop, and when displays change, the frame moves the shortest distance that puts all of it inside
  the nearest screen's visible area, and shrinks only if it is larger than that. The menu gets "Reset Position".
- The menu bar menu gets "Open Calendar", which goes to Front on the calendar.

## Panels and keys

Order and on/off come from settings; the calendar is always there.

- In Front, ← and → switch panels while nothing is being typed in. A terminal, an editor or a message field needs those
  keys itself, so once one has focus, plain arrows go to it.
- A second pair, **⌃⌥← / ⌃⌥→**, always switches, even while typing. Both pairs can be changed.
- Front opens with nothing focused, so the plain arrows work right after ⌥⌘K. Clicking a panel or pressing Return
  starts typing in it.
- Esc leaves Front only when nothing is focused, because terminal programs use it. ⌥⌘K always works.

### Terminal

SwiftTerm running the user's login shell in tabs. It keeps running between modes; closing a tab or quitting with
something still running asks first. This is the app's first third-party dependency.

### Messages

- **Reading:** the local Messages database, opened read-only, needs Full Disk Access. Names come from Contacts.
  Nothing is copied or stored.
- **Sending:** through Messages' scripting (iMessage, SMS, RCS). macOS asks once for permission to control Messages.
- **Reactions and edits:** by driving the Messages app through Accessibility. Messages has to be running and may flash
  to the front. The menu commands cover the latest message; older messages need its right-click menu, which is
  less certain. Apple also limits how long a message can be edited.
- **At launch** the app looks for those menu commands without pressing them. If they are missing, the reaction and edit
  controls are hidden, and reading and sending are unaffected. A failure in use hides them too, with a reason.
- A short trial comes first. Its result, a table of exactly what works, is reported before the controls are built.

### VS Code

Starts the user's installed VS Code with `code serve-web` on 127.0.0.1, a random port and a random token, and shows it
in a web view. First use asks the user to accept Microsoft's server terms. Without VS Code installed, the panel links
to the download. The server stops when Underlay quits.

### Claude

- **Chat:** the user's own `claude` command in streaming mode, with tools turned off.
- **Sessions:** lists Claude Code sessions, starts one in a chosen folder, and opens one in an embedded terminal.
- Both use the login the user already has in Claude Code. Without it installed, the panel says how to get it.

## Settings

One window with six pages, replacing today's Calendars and Settings windows:
**Account** (Google account, sign out, calendars), **Appearance** (light/dark/match, slider, 12/24-hour, week start),
**Shortcuts** (⌥⌘K and both panel pairs, with a warning if a shortcut is taken), **Panels** (on/off, order),
**Permissions** (Full Disk Access and Accessibility state, with a button that opens each), **General** (launch at login,
check for updates).

## Distribution

Nothing personal is hard-coded, and every outside tool is found at run time. Signing and Google verification stay
out for now, which has these effects until they are done:

- Downloads need "Open Anyway" in System Settings, and the main Homebrew repository will not take the app.
- Each update can drop Full Disk Access and Accessibility. So Sparkle is built last, and automatic
  updates should be switched on together with signing.
- Each person needs their own Google client file.

## Approaches considered

1. **One app, each panel a separate module behind a small panel interface** *(recommended)*. One install and one
   settings window; a panel that fails can be turned off alone.
2. **A window manager that places the real Terminal, Messages and VS Code windows.** Far less to build, and all of
   Messages would work, but macOS does not let an app embed another app's window, so it would not be one panel.
3. **Everything in web views.** Simple for VS Code and Claude; impossible for Messages and poor for the terminal.

## Build order

Each part gets its own task plan when it starts, and works on its own when it ends.

1. **Window and modes:** names, no blur, opaque Front, slider from 10%, lock, on-screen snapping, reset, widgets.
2. **Panels and settings:** panel switching, the settings window, custom shortcuts, appearance.
3. **Terminal.**
4. **Claude** (reuses the terminal).
5. **VS Code.**
6. **Messages:** trial first, then reading and sending, then whatever the trial proved.
7. **Updates and release:** Sparkle, GitHub release, setup guide.

## Open question

In Translucent, do clicks reach the calendar (open and drag events, as now) or pass through to the desktop? The first
request said pass through, in a note the second one replaced. This draft keeps the calendar clickable.
