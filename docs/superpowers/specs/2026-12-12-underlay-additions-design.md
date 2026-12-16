# Underlay additions: design

Status: **approved 2026-12-12** with four changes, all included below (Translucent is a click-through background layer,
widgets are never hidden, the blur stays, and there is an Apps panel). **Google Tasks, Notes, Spotify
and the calculator were added later the same day.** **Clay as an assistant, a first launch with Clay and an add-on marketplace were added
to the plans 2026-12-15, not yet approved in detail; later that day Free and Pro was decided and a scalability review added, then a Clay game for after launch, Mold, with Supabase as its backend.** Request: `2026-12-12-underlay-additions-request.md`.
Builds on: `2026-12-11-desktop-calendar-overlay-design.md`.

## Intent

Underlay grows from a calendar on the desktop into one place to work from: calendar, journal, apps, notes, calculator,
terminal, messages, calls, photos, clipboard, VS Code, Claude and Spotify, one shortcut away. It should be installable by other people later.

**Anti-goals:** the background calendar gets in the way of the desktop; a panel swallows keys the user is typing;
it claims a Messages feature works when it does not; it stores message content or tokens of its own.

## What was checked on this Mac (macOS 26.6), 2026-12-12

| Question | Finding |
|---|---|
| Window layers | From the bottom: wallpaper, desktop icons, widgets, app windows. The calendar was between icons and widgets. |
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
| Overlay | gone | calendar, just above the wallpaper | last used panel, above all windows |
| Above it | – | desktop icons, widgets, all app windows | nothing |
| Clicks | – | pass through to the desktop | go to the panel |
| Look | – | today's blur material at 10–100% (slider) | the same material at full strength, ignores the slider |
| Moving and resizing | – | locked | by the handle and edges |

- Desktop widgets are never hidden or changed in any mode.
- Translucent is for looking only: no buttons are shown, and opening, editing and dragging events happen in Front.
- **Background shows** (asked for 2026-12-13, in Settings → Appearance): what Translucent shows after Front. *Calendar* is the default. *Last tab* keeps the
  tab used last if it is a calm one: Notes, Spotify (only what is playing, large and without controls), Weather and the focus timer; since 2026-12-14,
  when the user asked for them, also Habits, Screen Time, the browser, Maps and GitHub (the web pages show whatever is open in them). Every
  other tab, such as Gmail, Slack, Messages and the terminal, goes back to the calendar, so mail, chats and files don't stay on the desktop.
  Panels that aren't shown keep running.
- The slider fades the whole background, text included.
- The background follows the date: when a new week starts and the current week was on screen, it moves to the new one.
- **Position:** on drop, and when displays change, the frame moves the shortest distance that puts all of it inside
  the nearest screen's visible area, and shrinks only if it is larger than that. The menu gets "Reset Position".
- The menu bar menu gets "Open Calendar", which goes to Front on the calendar.
- Signing in happens in its own small window, since the background can't be clicked and Front would cover the browser.

## Google Tasks in the calendar

Added 2026-12-12, after approval, at the user's request.

- **Where:** tasks are all-day entries on their date, below that day's all-day events, with a circle in front. A
  completed task stays, struck through and dimmed. The Tasks API can neither read nor write a task's time, so a task
  that has one in Google Calendar also shows here without it, and its time is left alone.
- **Overdue:** today gets one "N pending tasks" entry for the open tasks of the past 365 days, as in Google Calendar.
  Clicking it lists them. They also stay on their own days.
- **Doing (Front only):** the circle completes or reopens. A click opens the details, with Edit and Delete. Dragging
  moves a task to another day. The editor has title, date, list and notes; changing the list moves the task. "+" offers
  New Event and New Task.
- **Assigned tasks** (from Docs or Chat) show too. Deleting one also deletes the original, so that asks first.
- **Lists** are switched on and off next to the calendars.
- **Permission:** a sign-in from before this feature has no Tasks permission. The calendar keeps working, and the
  calendars page offers "Turn On Google Tasks", which opens Google's consent page once. If the Tasks API is off in the
  Google Cloud project, the same place says so and links to the page that turns it on.
- A Tasks problem never hides or blocks the calendar.
- Not possible through the API: times, repeat rules, and moving a repeating task to another list.

## Panels and keys

Order and on/off come from settings; the calendar is always there. Until the user sorts them (2026-12-14, the user's order): Calendar, Messages, Terminal, VS Code, Spotify, Gmail, Claude, Browser, Drive, GitHub, Slack, Files, Apps, Notes, then Calls, Maps, Weather, Photos, Clipboard, Calculator, Journal, Focus, Habits, News, Screen Time.

- In Front, ← and → switch panels while nothing is being typed in. A terminal, an editor or a message field needs those
  keys itself, so once one has focus, plain arrows go to it.
- A web page (Maps, Gmail, Slack, Drive, the Browser) keeps them only while something in it takes text: a field, a text area, an
  editor, or a frame, whose inside can't be seen. A script in a world of its own tells Underlay when that changes; the page can't see
  it. So ← and → leave the Waze map (asked for 2026-12-14: they were stuck there). VS Code's page always keeps them.
- A second pair, **⌃⌥← / ⌃⌥→**, always switches, even while typing. Both pairs can be changed.
- Front opens with nothing focused, so the plain arrows work right after ⌥⌘K. Clicking a panel, pressing Return or
  just typing a letter starts typing in it (letters since 2026-12-13; the first one is kept).
- Clicking the tab of a panel made for writing (Journal, Messages, Terminal, VS Code, Claude) puts the cursor in it. The
  editors for events and tasks open with the cursor in the title.
- Esc leaves Front only when nothing is focused, because terminal programs use it. An open popover closes first. ⌥⌘K
  always works.
- **Look of Front** (2026-12-13, at the user's request: still see-through, but firmer): a light tint over the blur, a
  slightly denser header band with a hairline below it, a fine outline, a shadow, and the tabs in one rounded group with
  the chosen one filled in the accent color. Translucent looks as before.

**Too many icons (2026-12-13) †:** the row leaves 300 points of the header to the panel's title and controls. Tabs that don't fit are in a … menu at
its end, which gets a dot when one of them has a badge. The tab on screen always has an icon.

### Tab switcher

Asked for and **approved 2026-12-13**, with ⌥⇥ and ⇧⌥⇥. What the user decided comes first; what is marked † was proposed and approved.

**Decided:** a shortcut and a menu button open a wheel with 8 favorite tabs, always in the middle of the screen (changed 2026-12-13; at first it was around the pointer). Moving
toward a slice and releasing, clicking, or 1 to 8 picks one; Esc closes it. A palette, opened by the same shortcut pressed twice
or by its own, lists every tab, filters while typing, and Return opens the choice. The wheel starts with the 8 most used tabs. Tabs
are pinned and swapped in Settings, and with "Add to wheel" and "Remove from wheel" in a tab's right-click menu. Pinned ones stay
where they are. Both look see-through, like Front.

**Proposed †**

- **Where it works:** in every mode and over every app, in a small window of its own. Choosing a tab goes to Front on it. Esc, or a click
  beside it, leaves everything as it was, the keyboard included.
- **Shortcuts:** ⌥⇥ for the wheel, as it can be held with the left hand while the right one moves the pointer, and ⇧⌥⇥ for the palette. Both
  can be changed in Settings.
- **Hold or tap:** hold, move toward a slice, release: done. A release in the middle, or a short tap, leaves the wheel open for a click or
  a number. Pressing the shortcut again while it is open turns it into the palette.
- **Place:** the middle of the screen the pointer is on, whether it was opened with the shortcut, the menu bar item or the button at the
  left end of the tab icons. While the keys are held, the slice under the pointer counts on the wheel; beside the wheel, the slice that
  points toward the pointer, however far away (2026-12-14: the direction moved since the press didn't follow the pointer, so the user
  saw a slice lit that wasn't where the pointer was).
- **Palette:** tabs used last come first; ↑ ↓ move; a match at the start of a word comes before one inside it.
- **Most used:** nothing counts this today, so counting starts with this part: a visit counts after two seconds, recent weeks count more, only
  numbers per tab are kept, only on this Mac. Until then the wheel has the first 8 tabs of the row.
- **Calm:** 1 is at the top and the numbers go clockwise. The choice changes at most once a day, and a tab that stays keeps its slice; a new one
  takes the slice of the one that left.
- **Removed** tabs don't come back by themselves. With 8 pinned, "Add to wheel" asks which one to replace.
- **Tabs that are turned off** are in neither, but keep their pin. With fewer than 8 there are fewer slices.
- **Settings → Panels** shows the wheel: drag to swap, click to pin or let go.
- With Reduce Motion it appears without the short zoom. VoiceOver gets the palette's list.

**Settled while building it:** while Front is open, the palette starts with the tab on screen and has the one before it chosen, so that Return goes
back and forth. A press shorter than a quarter of a second is a tap. A click beside the wheel or the palette only closes it and doesn't reach the app
below. A tab that is on the wheel without a pin has "Keep on Wheel" in its menu.

To watch when building it: saved shortcuts are read as a whole, so adding two must not reset the ones a user changed; the
global shortcut code handles one key and no release yet.

*Considered and not chosen:* drawing it inside the overlay. Simpler, but it would work only in Front, where the tabs are in view anyway.

### Apps

A grid of the apps installed on the Mac (Applications folders of the system and the user) with their icons, and a
search field. Clicking one, or Return on the selected search result, opens it and drops to Translucent so the app is
in view. Apps that are running have a dot.

### Notes

Two lists to switch between, **General notes** and **Coding notes**. Coding notes are the ones tied to a file and line,
from every known project together, each with its project's name. Both lists show the newest change first and have a
search field. Notes can be added, edited and deleted.

- Clicking a coding note opens its file at its line in the VS Code app and drops to Translucent. If the line has moved,
  it is found by its text.
- Storage is the format in `docs/notes-format.md`: one file per project, one for general notes. A separate VS Code
  extension will use the same files, so the format is a contract. Changes made by other tools show up at once.
- Projects are added in Settings → Panels, or by another tool through `projects.json`.
- Until the extension exists, a coding note is added in the panel by choosing the file and typing the line number.
- Nothing is written to a project folder until a code note is added there.

### Calculator

A list of lines on the left, the graph on the right. One line is one thing, and everything updates while typing:

| Line | Result |
|---|---|
| `12% of 80`, `2(3+4)^2`, `sqrt(2)` | The answer at the end of the line. `ans` is the answer above. |
| `y = x^2 - 3`, `f(x) = a sin(x)`, `sin(x)` | A curve in its own color, which can be hidden. `f` can be used in other lines. |
| `a = 2` | A variable with a slider; its range and step can be changed, and it can play by itself. |
| `(2, 3)`, `(a, f(a))` | A point. |

- **Math:** + − × ÷ ^ !, %, brackets, implied multiplication (`2x`, `3 sin x`), roots, powers, logarithms,
  trigonometric functions with inverses and hyperbolics, abs, round, floor, ceil, min, max, mod, π and e. Degrees or
  radians. A keypad with these can be shown for use without the keyboard.
- **Graph:** drag to pan, scroll or pinch to zoom around the pointer, buttons for zoom, both axes alone, and back to
  the start. Grid and labels adapt. Gaps such as in `1/x` and `tan(x)` are not joined by a line.
- **Points of interest** in view are marked: where a curve crosses the axes, its highest and lowest points, and where
  two curves meet. Clicking one shows its coordinates; clicking a curve traces it. They are found numerically, so they
  are rounded, and one where curves only touch may be missed in rare cases.
- An unfinished or impossible line says what is wrong with it (`1/0` is "undefined") and leaves the others alone. Lines
  that define each other in a circle say so.
- The lines, sliders and view are kept between launches. Clicking an answer copies it.
- Settings → Panels: degrees or radians, number of decimals.
- The math is Underlay's own code; no web page, no library, no network. **Left out for now:** inequalities, implicit and
  polar curves, tables, statistics, symbolic algebra.

### Terminal

SwiftTerm running the user's login shell in tabs. It keeps running between modes; closing a tab or quitting with
something still running asks first. This is the app's first third-party dependency.

Only a command in the foreground counts for that question. Background jobs end with their tab, except those told to
outlive it (`nohup`), as in macOS's own Terminal.

Added 2026-12-13 at the user's request: `code` with a folder or `.code-workspace` file opens it in the VS Code panel, and
`code` alone goes there. `code --vscode …` is VS Code's own command, and so is everything else: files, options, several
arguments, scripts, pipes, and shells started inside this one. Other terminals are not affected.

- The shell gets a function, through a `ZDOTDIR` of Underlay's that hands over to the user's own files at once; none of them is
  changed. This works in zsh only. A `code` function of the user's wins.
- The function asks with an escape sequence that carries a key made for that tab. Text that only passes through the terminal,
  such as a file from the internet, doesn't know the key and can't open anything.
- With the VS Code panel turned off, the folder opens in VS Code.

### Gmail and Slack

Asked for 2026-12-13: the real web apps inside a tab, with an unread badge. What is marked † is the builder's choice.

- **Tried without an account, 2026-12-13:** both sign-in pages load. Slack turns away browsers it thinks are old, so the page gives the name and
  version of the Safari that is installed, whose engine it is. Whether Google lets a user in is only seen after the address or password.
  If it refuses, the panel says so and offers the browser; nothing tries to get around that. Then Gmail is built on the Gmail API instead: read,
  search, reply, compose, archive, labels, attachments, and nothing is sent before Send is pressed.
- **What stays in the tab:** the app, its own windows (a message, an attachment) and signing in, which can lead over a school's or company's
  pages. While it isn't the app's own page, the header names whose page it is †. Links in mail and messages open in the browser.
- **Windows inside the tab** (asked for 2026-12-14, after Drive's "Add another account" opened a floating window): a window that a page opens lies over
  the page in the tab, with a bar that names whose page it is and a Close button; Back in the header goes back in it, or closes it. Nothing floats above Underlay.
  A window that started at Google's account pages (add, choose or sign out of an account) and reaches the app's main page hands that page to the tab and
  closes; Gmail's link to another account opens in the tab at once. Sign-ins that answer the page that opened them (`/o/oauth2`, `/gsi/`) stay a window
  until they close themselves, as that page waits for them.
- **Badge:** Gmail's number comes from the feed it has for each account, else from the page's title; Slack's from its title, a dot if there
  is no number. Once a minute and when the title changes. Nothing else is read from the pages, and nothing is stored.
- **From the start †:** once signed in, the page loads in the background a few seconds after Underlay starts, so that the badge is there. A switch in
  Settings turns this off, which saves memory.
- **Sign-in** is kept in web storage of its own: one for Google's sites, one for Slack. Underlay never sees the password. Settings can sign out
  and delete it.
- **Not here †:** the camera and microphone (Slack's huddles), and the sites' own alerts.

### Drive

Asked for 2026-12-13 as "Google Workspace": recent Docs, Sheets, Slides and Drive files, opened in a tab. What is marked † is the builder's choice.

- **Google Drive's own page** †, as with Gmail, starting at its list of recent files. A list made by Underlay would need the Drive API: another permission, and another
  step in everyone's Google Cloud project.
- **Files open in the tab**, also when Drive asks for a new window; Back returns to the list. Links in documents to other places open in the browser.
- **Sign-in** is shared with Gmail, and so is signing out in Settings. If Google refuses the sign-in, the panel says so and offers the browser.
- There is no badge, and nothing loads before the tab is opened.

### Maps and when to leave

Asked for 2026-12-13: the Google Maps website in a tab, signed in so that saved places show, and leave-by notes on events that have a place. What is
marked † is the builder's choice.

- **Maps** is Waze's own page since 2026-12-14, as asked for, with its own cookies †. It was Google Maps before. Pages outside Waze's map open in the browser.
- **Location:** macOS gives web pages inside other apps no location, so Underlay asks macOS itself and answers the page †: only the main page of www.waze.com, and only once
  the user has allowed it. If macOS already allowed Underlay for the weather, Underlay asks once more, by Waze's name †.
- **The note** stands under the time of an event: "Leave by 2:15 PM · 18 min drive". In a narrow column it is shortened, down to the time alone; on an
  event of one line it shows only if it fits. From that time on it says "Leave now" in bold, until the event starts †. The event's details show the same with both
  addresses, so that a mistaken place is seen.
- **A click** on the note opens the route: a drive in the Maps tab, or in the browser if that tab is off. Waze only knows driving, so a walk or public transit opens in Apple Maps †. A click elsewhere on the event opens its details as before.
- **Off until an address is chosen** † in Settings → Panels → Calendar, which is also where to choose driving, walking or transit. The ways always start
  at that address. So Underlay needs no location permission, and no place goes to Apple before the user agrees. The details of an event with a place lead there.
- **Which events** †: those on screen that start in the next 24 hours, have a time and a place, and weren't declined. Web addresses and names of video calls
  aren't places. Apple Maps finds something for almost any text, so what it finds must share more than half of its words with the event's place. Ways under a
  minute or over 4 hours get no note.
- **Traffic**: Apple Maps is asked for the way that arrives when the event starts, every 30 minutes †, and every 5 † from two hours before leaving. After a failure
  the last note stays, and Underlay asks again after 2 minutes.

### Browser

Asked for 2026-12-13: a tab with back, forward and an address bar. What is marked † is the builder's choice.

- Back, forward, reload or stop, the address field, and a button that opens the page in the user's browser †. ⌘[, ⌘], ⌘R and ⌘L
  as in other browsers. It has no bookmarks or list of visited pages †.
- **Tabs** (asked for 2026-12-15: "can there be multiple tabs for browser"): + beside the address field and ⌘T open an empty one, right after
  the chosen one, with the keyboard in the address field. A strip under the field shows them once there are two: the chosen one raised, each
  with its close button (shown on the chosen one and on hover), a spinner while loading, and Close Tab and Copy Address in its right-click
  menu. ⌘W closes the chosen tab and chooses its right neighbor, or else its left one; ⌘⇧T reopens the last closed one at its address
  (the last 20 are kept, without their history); ⌘1 to ⌘8 choose by place and ⌘9 the last; ⌃Tab and ⌃⇧Tab go round. A link from another tab
  of Underlay opens in a tab of its own. Translucent shows the chosen tab's page, as before.
- **Side by side** (asked for 2026-12-15: "two pages can show next to each other in a split view"; design in
  `2026-12-15-browser-split-view-design.md`): two tabs share the page area. **Show Beside Current Tab** in a tab's right-click menu pairs it
  with the chosen tab, on its right; the split button beside + and **Open New Tab Beside** open an empty page on the right, with the keyboard
  in the address field. A pair is one chip on the strip. The side last clicked is active, with a faint outline: the address field, the
  buttons and ⌘W act on it. The divider drags, keeping each side at least 320 pt, and a double-click makes it half and half; narrower than
  that, only the active side shows. Closing one side leaves the other as a normal tab; **Separate Tabs** splits the pair. ⌘1–⌘9 and ⌃Tab
  count a pair as one place. New tabs go after the pair. Translucent shows both pages. Two pages per pair, no split inside a split. Keep
  Tabs saves the pairs and the divider's place.
- **Keep tabs when Underlay quits** (Settings → Panels → Browser; asked 2026-12-15, "Keep my tabs", so on unless turned off): the open tabs'
  addresses (web ones only, at most 100) and titles, and which was chosen, in Underlay's settings, written at each change. No history and no
  closed tabs. At the next start they come back without loading; the chosen one loads when the tab is shown, any other when it is chosen.
  Quitting or turning the panel off closes the pages and keeps the tabs. Turning the setting off forgets them, and so does Delete Cookies
  and Data. The privacy notes in Settings say so.
- **The address field** takes an address, or words to search with Brave Search (the default since 2026-12-15), Google or DuckDuckGo, chosen
  in Settings → Panels → Browser. What is typed is only sent with Return, so
  there are no suggestions. Pasted commands such as `javascript:` are searched for and never run.
- **Only secure connections †:** plain `http` addresses are opened with `https`, except on this Mac (`localhost`). A form that would be sent
  over a connection that isn't secure is not sent.
- Links that ask for a new window open in a new tab, chosen; with ⌘ held, behind the chosen one. Small windows that a page opens for something, such as signing in, lie over the page inside the tab,
  with Close at the top (since 2026-12-14; they were windows of their own before).
- The camera and microphone are refused, downloads and uploads ask for a place or file. `mailto:` links go to the mail app only after a click;
  other kinds of links are refused with a message.
- Cookies are kept apart from those of Gmail and Slack. Settings can delete them. Links in mail and messages still open in the user's browser.

### Messages

Reading, sending and alerts were built 2026-12-13, reactions, edits and pins on the same day after the trial below.
What is marked † is the builder's choice.

- **Conversations:** the newest first, with search by name †. Several chats with the same number are one line †. Junk is left out and muted
  ones are marked, as in Messages. A muted one gives no alert.
- **Muting** (asked for 2026-12-14): the bell beside the open conversation's name, and Hide Alerts / Show Alerts in a conversation's right-click menu,
  press Messages' own command on that conversation through Accessibility, while Messages stays hidden. So it holds on the user's other devices too.
  The list of muted conversations belongs to Messages and syncs over iCloud, so Underlay never writes it. Messages is first shown the conversation's
  newest text, as for reactions: finding it there proves the selected conversation is the right one. It counts once Messages' list says so; if another
  conversation changed instead, that one is put back and nothing counts as done.
- **Unread:** there is no way to tell Messages that a text was read. Underlay's own mark goes when the conversation was open here, and
  comes back after a restart; in Messages the text stays unread.
- **Sending** is confirmed by the text appearing in the database. If it doesn't within 30 seconds, the panel says that it may not have been sent.
  Underlay never sends a text a second time by itself. A refused text goes back into the field.
- **Not here †:** new conversations, and opening one conversation in Messages. A button opens the app for these.
- **Safety †:** only web, mail and phone links can be clicked. Pictures, videos, audio and PDFs open; other files are shown in Finder.
- **Reading:** the local Messages database, opened read-only, needs Full Disk Access. Names come from Contacts.
  Nothing is copied or stored.
- **Sending:** through Messages' scripting (iMessage, SMS, RCS). macOS asks once for permission to control Messages.
- **Pictures and files** (asked for 2026-12-13): attached with the paperclip, by dropping them on the conversation or by pasting. They wait above
  the field, each can be taken out again, and nothing goes out before Send. Each is a message of its own, then the text. Not folders, and
  nothing over 100 MB. What comes in is shown in the conversation: pictures, the first image of a video, the first page of a document.
  - Messages' helpers may read only a few folders. Tried 2026-12-13 with one small picture: from a normal folder and from
    `/private/var/tmp/com.apple.messages` it failed ("Not Delivered", error 25); from `~/Library/Messages/Attachments` it was delivered. So Underlay
    puts a copy in `Attachments/Underlay` there, which needs Full Disk Access. The copy stays, as Messages goes on using it.
- **Pinned conversations** are at the top as circles, in the order they have in Messages. Pinning itself is done there.
- **Reactions and edits:** in the Messages app through Accessibility, as there is no other way. In the window of Messages each text has a
  command for each reaction, and one for editing. Underlay opens the conversation there and uses them.
  - The six standard reactions, and taking one back, also an emoji. Other emojis can't be added, since Messages only offers a few that change.
  - Editing one's own texts for 15 minutes, as in Messages. It takes only what was typed while it is in front, so it comes to the
    front for a second or two and then goes back.
  - Underlay compares the text, its sender, its time and the texts around it, and does nothing if there is any doubt which one is meant.
    A change counts only once it is in the database.
  - Not for SMS †, where a reaction would go out as a text of its own. Only with Messages in English so far, because the commands have no other name.
  - Opening the conversation there can mark its texts as read, and the other person may see that.

Trial of 2026-12-13 on macOS 26.6, with three test texts in a conversation the user chose:

| Tried on the test texts | Result |
|---|---|
| Send | Works. macOS asks once |
| React, change it, take it back | Works while Messages is hidden, in 0.1 s |
| React when Messages isn't running | Works, it starts hidden, 2.2 s |
| React to a text that isn't the newest | Works |
| Edit while Messages is hidden | Doesn't work: "Send edit" does nothing |
| Edit with Messages in front for a moment | Works, 1.4 s |
| React to the other person's text | Not tried |

**Permission after a new build (found 2026-12-13):** the app has no certificate, so macOS ties a permission to one exact build. After the next build
the switch in System Settings still shows "on", but for the old build, and turning it off and on or adding the app again kept the old one. Deleting the entry
(`tccutil reset`) helps, and Settings → Permissions does that with "Ask Again…" for Accessibility and Screen Recording. Signing with a certificate ends this: `scripts/build-app.sh` uses the
self-signed certificate "Underlay Local Signing" if the Keychain has it, and macOS then ties the permission to that certificate. Releases stay without
one, as it means nothing on another Mac. With the key on "Always Allow", any program running as the user can sign something as Underlay and get
its permissions. Only the app itself is signed with it since 2026-12-14, not Sparkle and no test copy, so a key that asks each time asks once per build.
The user decided on 2026-12-14 that macOS asks each time; the steps are in `docs/releasing.md`.

**Nobody else gets Underlay's permissions (2026-12-14).** Full Disk Access is for Messages and Calls only. Three ways around that are closed:
- *Code inside the app:* the hardened runtime keeps other programs from loading code into Underlay, and a library constraint in its signature lets macOS
  load only the exact Sparkle it was built with. Before, a swapped `Sparkle` file ran with all permissions. Started by force in Intel mode on a Mac with
  Apple silicon, Underlay ends at once, since Rosetta's translation counts as another library.
- *Programs Underlay starts:* macOS counts them as part of the app that started them. So the shell, `claude`, `gh`, VS Code's server and its extensions could
  read Messages. They answer for themselves now (`ChildProgram`, and `OwnResponsibility.c` for SwiftTerm). In return macOS asks for them by their own
  name, for example when a command in the Terminal panel wants to read the Documents folder.
- *Questions of web pages* name the site that asks, so that no page can speak as Underlay.

**Security checks.** How one is done is in `.claude/skills/security-check`; its first half is `scripts/security-check.sh`, which also runs before each release.

- 2026-12-14, up to the commit that added this line: the first complete one. Found and fixed, besides the three above: no hardened runtime; links in invitations, tasks and Claude's answers that
  could start programs; Sparkle 2.10.1 had an open report (it concerns sandboxed apps only, which Underlay isn't; now 2.11.0); the list of versions wasn't signed, so whoever
  got into the GitHub account could have changed its links; allowing the location for the weather would have given it to Waze as well. An update was tried on a test app packaged like
  Underlay: the good one is installed and starts, and a list without a signature, one signed by someone else, and a changed download are refused.
  **Not checked:** an update of Underlay itself from GitHub, an app signed by Apple, and Macs with Intel. **The user's decision:** whether the Keychain asks before the signing certificate is used; as it
  is, every program of the user can sign as Underlay and so get its permissions.
- 2026-12-14 23:50, from a06f4ff up to the commit that added this line (pop-ups in the tab, muting in Messages, the icon, the look of Front, ← and → in pages,
  Match wallpaper, Spotify's recently played, the Dock icon, the Clock tab). `scripts/security-check.sh` on a copy: nothing failed. Pop-ups now lie in their tab but
  keep the configuration WebKit gives them, as when they were windows, and their links go through the same tested `site.decide`. The script that tells whether a field
  of a page is in use runs in Underlay's own world and is only heard from the main frame, so a page can at most make ← and → stay in it. Muting presses Hide Alerts
  only when exactly one conversation is selected and its newest text is the one shown. A broken, an empty and a 100 000 × 100 000 wallpaper give no picture in 0.01 s,
  and Underlay keeps its usual colors. The Clock keeps only time zone names that macOS knows. Found: the README didn't say what Spotify and the wallpaper are used for;
  now it does. **Not checked:** muting against a Messages window that changes while it is pressed, and the Dock icon with Stage Manager.
- 2026-12-15 07:54, from 0f2827c up to the commit that added this line (the calls alert and card, the look of each tab, the Dock icon off, the
  Controls tab). `scripts/security-check.sh` on a copy: nothing failed. Controls starts no program: Finder is opened again by its fixed path.
  It opens only System Settings links written into Underlay. It writes other apps' preferences only under fixed keys, with values from its
  own switches and sliders, and a screenshot folder the user picks in an Open panel. The Dock script holds numbers and fixed words only
  (tested). Bluetooth is asked for at the first click on its switch (NSBluetoothAlwaysUsageDescription added; listed in Settings →
  Permissions with Automation). The demo has its own made-up Mac and the offline card does nothing to Wi-Fi in it. Not checked: any change
  on a real Mac (none was made), and what the private Bluetooth, brightness and Night Shift functions do on a later macOS.
- 2026-12-15 08:06, from 4596d00 up to the commit that added this line (one Underlay at a time; the Clock's figures). `scripts/security-check.sh`
  on a copy: nothing failed. A second Underlay now posts a distributed notification, `<bundle id>.reopen`, and quits; the running one
  then goes to Translucent. Any program may post it, and all it does is what opening the app already does, so it carries nothing and
  nothing is read from it. A `--demo --snapshot` copy doesn't hand over, so the check's own copies still start beside a running Underlay
  (tested: the lab stayed Hidden). **Not checked:** an update by Sparkle, whose relaunch should find the old Underlay already gone.
- 2026-12-15 08:23, from 6553a9e up to the commit that added this line (accessory batteries, routes that a macOS update may break, the
  Clock's new face). `scripts/security-check.sh` on a copy: nothing failed. Controls now starts `/usr/sbin/system_profiler` with fixed arguments
  through `runCommand`, so without Underlay's permissions, only while the tab is open. Its answer is read as JSON only below 4 MB; levels outside
  1–100 are dropped; names are cut to 60 characters and only shown. The brightness buttons post the two brightness keys and nothing else, on a
  click, and only with Accessibility. The routes' memory is a dictionary of three fixed names and the macOS version, in Underlay's settings.
  **Not checked:** that system_profiler's own responsible process is itself (it ends in 0.1 s; `runCommand` is the path checked before).
- 2026-12-15 08:32, from 32947eb up to the commit that added this line (Browser tabs, song covers). `scripts/security-check.sh` on a copy:
  nothing failed. A page can now open a tab, but only as a window it was let open before (WebKit allows that only on a click, as
  `javaScriptCanOpenWindowsAutomatically` is off); the tab's page goes through the same decisions as any other page. Tabs keep no history on
  disk; the closed tabs' addresses live in memory and go with Delete Cookies and Data. A song's cover: Underlay asks the Spotify app only with a
  permission it already has (`AEDeterminePermissionToAutomateTarget` without asking), takes only an https address, and writes a picture only,
  in the temporary folder, under a name of its own. **Not checked:** a cover address that answers with far more than 5 MB is read whole before
  it is refused; the address comes from the Spotify app.
- 2026-12-15 09:01, from 38fd95c up to the commit that added this line (Keep tabs). `scripts/security-check.sh` on a copy: nothing failed.
  Underlay now writes the open tabs' web addresses and titles to its settings (`~/Library/Preferences/local.underlay.Underlay.plist`, readable
  only by the user: `-rw-------`). What it reads back is only web addresses (a saved `javascript:` or `file:` one is dropped, tested), at most
  100, titles cut to 200 characters; a restored tab loads through the same decisions as a typed address. Turning the setting off and Delete
  Cookies and Data remove the list. **Not checked:** another app of the user's writing a list into Underlay's settings, which it could do with
  any setting.
- 2026-12-15 16:30, from 5eadb37 up to the commit that added this line (Clay with the Rive runtime, his glass, Brave Search as the Browser's
  default). `scripts/security-check.sh` on a copy: nothing failed; rive-ios 6.32.0 is the newest, with no reports, and the app's library
  constraint now allows exactly this Rive runtime besides Sparkle. Rive starts no program and downloads nothing by itself here: files are
  loaded from data, with no loader for hosted assets. **Found and fixed:** a `clay.riv` in `~/Library/Application Support/Underlay/Clay`,
  which any program of the user's can write, was parsed inside Underlay, with Full Disk Access, and Rive can run scripts in a file. That
  folder is now read only while Settings → Appearance → "Play animations from Clay's folder" is on (off by default, tested), a link there or
  a file over 20 MB is refused (tested), and Clay's log names the file without its path, which held the user's name. **Not checked:** a
  crafted `.riv` against Rive's parser; the file inside the app is covered by the app's signature. Brave Search only receives what is typed
  in the address field after Return, as Google did.
  **The user's decision (later 2026-12-15):** the setting is **on by default**. So by default, any program of the user's can still have
  Underlay parse a file of up to 20 MB with its permissions; links stay refused and the log still names no path. Turning the setting off
  closes it.
- 2026-12-15 23:27, from 54e0149 up to the commit that added this line (⌥⌘\ and the slide-out panel, Browser tabs side by side, closed pages
  going silent, Clay's face on alerts, Mold's first offline part). `scripts/security-check.sh` on a copy: nothing failed. Nothing in it
  starts a program, opens a link, listens, sends anything, logs, or needs a permission or a package. Saved Browser pairs from the file are
  checked (tested before). **Found and fixed:** `mold.json`, which any program of the user's can write, could crash Underlay: a date key
  with a year past 9999 overflowed the day count, and very large saved weights trapped turning the score into a whole number (shown with
  such a file; now years outside 1 to 9999 are ignored and points are clamped before converting, tested). Saving replaces a link in the
  file's place rather than writing through it (tested). **Not checked:** SceneKit's own drawing of the clay mesh, which only ever comes from
  Underlay's grid; a huge `mold.json` is read whole, as `habits.json` is.
- 2026-12-16 14:50, from ca0c9f5 up to the commit that added this line (the pictures of Clay taken out, one look in every tab, the call
  screen, half-screen text, the calls fixes after trying them). `scripts/security-check.sh` on the installed build: nothing failed. Nothing
  in it starts a program, opens a link, listens, sends anything, writes a file or adds a package; the build copies fewer files. **New
  permission: Camera**, in `scripts/Underlay.entitlements` and `NSCameraUsageDescription`, asked only at the click on Video Here, and shown
  in Settings → Permissions. The picture goes only to a preview layer in the Calls tab; no frame is read, kept or sent. New Accessibility
  reads go only to FaceTime's windows (roles and frames of its controls, no titles or names, at most 25 levels deep, 1 s timeout), and
  Raise only to the call's own FaceTime or Phone. The one logger (`calls`) writes counts, sizes and error codes, no names. **Not checked:**
  a real FaceTime call (none was placed), so neither the camera prompt nor what FaceTime's Accessibility tree looks like during a call;
  if it differs, its controls may show, but nothing more is reached.
  **Later the same day** (covers instead of cuts, a sharp picture, End): no new permission, program, file or log text. New Accessibility
  actions go only to FaceTime and Phone: FaceTime's window in the corner is resized (and resized back), and when End finds no End button,
  the close button of the call's window is pressed, only for the window Underlay put into the corner or the app's only window. **Not
  checked:** all of it in a real call: that closing FaceTime's window ends the call, that FaceTime lets its window be resized in the corner
  and draws a sharper picture then, and how the frosted patches look over the video.

### VS Code

Starts the user's installed VS Code with `code serve-web` on 127.0.0.1, a random port that is then kept (the editor's
own storage belongs to it) and a new random token at each start, and shows it
in a web view. First use asks the user to accept Microsoft's server terms. Without VS Code installed, the panel links
to the download. The server stops when Underlay quits.

It has a data folder of its own (`~/Library/Application Support/Underlay/VSCode`), apart from the VS Code app's, so the
app's extensions and settings are not there, and Settings can delete all of it. A sign-in that returns through the
browser may not finish, because the browser does not have the editor's cookie.

### Claude

- **Chat:** the user's own `claude` command in streaming mode, with tools turned off.
- **Sessions:** lists Claude Code sessions, starts one in a chosen folder, and opens one in an embedded terminal.
- Both use the login the user already has in Claude Code. Without it installed, the panel says how to get it.
- After a restart the chat starts empty, with a button that continues the last one. Its earlier messages are not shown: Claude
  Code calls the files it keeps them in internal, so there is no supported way to read them.
- Needs Claude Code 2.1.259 or later. Underlay itself keeps only the last chat's ID, the chosen model and the folders of recent
  sessions.
- Sessions are closed with Underlay or their tab, after a question; Claude Code keeps their conversation. Background sessions go on.
- **Duet** (asked for 2026-12-13): the third part of the switch is Claude Duet's own web page, `claude.ai/messages`, built like the Gmail and Slack tabs: signing in
  stays in the tab, links to other places open in the browser, and Settings can sign out and delete the data. It has its own sign-in, as a web page can't use
  Claude Code's. It works without Claude Code, is loaded only when it is chosen, and the panel opens on it again if it was shown last †.
  Tried without an account 2026-12-14: the sign-in page opens. Signing in has not been tried.

### Spotify

**Beside the player** (asked for 2026-12-14: the room around it was empty): in a window wide enough for both, Recently Played at the
left (click one to play it again) and Up Next at the right, six each, on glass, loaded when the tab is shown and when the song changes. A side
with nothing in it is left out. Recently Played needs a permission that sign-ins from before didn't ask for; then it says so, with a button
to Spotify's settings. The covers are never blurred or cut: Spotify asks that they be shown whole, so the light behind the player takes the
cover's color instead.

**Look:** inspired by the iPod: a screen with a list menu on top and a round click wheel below it. No Apple logo, name
or copied artwork. Since 2026-12-13 the body is glass like the rest of Front: light in the cover's color and the season's behind it, the season resting on
its top edge, and the wheel's marks lit in the season's colors. With decorations off, only the cover's color. Spotify's own rules apply to everything from Spotify (see "Branding").

**Click wheel:** dragging around the ring, or scrolling on it, moves the selection in a menu and changes the volume on
Now Playing. The center button selects. On the ring: Menu (back), previous, next, play/pause. The same with the
keyboard, without clicking first: ↑ ↓ move, Return selects, Esc goes back and from the top menu leaves Front, Space
plays or pauses. Typing a letter opens Search with it. ← → keep switching panels.

**Menu:** Now Playing, Lyrics, Search, Playlists, Liked Songs, Albums, Artists, Podcasts, Queue, Devices.

| Screen | What it does |
|---|---|
| Now Playing | Artwork, title, artist, album, position (click to seek), add to Liked Songs, volume |
| Lyrics | See below |
| Search | As you type: songs, artists, albums, playlists, podcasts, episodes. At most 20 of each kind (Spotify's rule), then a link into Spotify. |
| Playlists | Yours and followed ones. Create, rename, describe, public or private, add, remove and reorder songs. Only your own can be edited. Spotify can't delete a playlist for other apps, only take it out of the library, and hides the songs of other people's playlists from them; those can be played. |
| Liked Songs, Albums, Artists, Podcasts | The library. Save and remove. An artist opens to their albums, a podcast to its episodes. |
| Queue | What plays next; add songs to it. The API can't remove or reorder. |
| Devices | Where Spotify can play; choosing one moves the music there. |

Two sources, and the panel is useful with only the first:

1. **The Spotify app's scripting,** no sign-in: Now Playing and its controls for music playing on this Mac. macOS asks
   once for permission. The panel follows the app's change notifications instead of asking constantly. Looking
   never starts Spotify. Playing something does, but only if no other device takes it (2026-12-13, at the user's request): then the app is started
   hidden, without a window or the keyboard, and the panel controls it. A device that is in use, such as a phone, keeps the music, which needs
   the sign-in below. If the app is not installed there is a link to "Get Spotify Free".
2. **The Spotify Web API,** after signing in: everything else, and Now Playing when the music is on another device. Menu
   entries that need it are shown before sign-in and lead to the setup steps.

**Lyrics** come from LRCLIB (lrclib.net; free, no key), not from Spotify. The screen can be turned off in Settings →
Panels; then the menu entry is gone and nothing is sent to LRCLIB.
- Timed lyrics scroll with the song, the current line highlighted; seeking and pausing are followed. Scrolling by hand
  pauses the following until the next "back to now" or song. Clicking a line seeks to it.
- Without timed lyrics the plain text is shown and scrolls by hand. An instrumental says "Instrumental".
- Otherwise the screen says **"No lyrics found"**. A failed connection says so instead, with Try Again, because that is
  not the same thing. Podcasts have no lyrics.
- A lookup happens only while the Lyrics screen is open, and sends the song's title, artist, album and length.
  Nothing about the user. Results are kept in memory until quitting. `Retry-After` is honored.
- It works without the Spotify sign-in.

Shuffle and repeat are beside the wheel on every screen. Repeat goes from the list to the song to off, as in Spotify. The Spotify app only tells
whether it repeats, so with a sign-in the Web API is asked every ten seconds while the panel is open; without one, repeat on this Mac is only on or off. A Spotify sign-in ends after about six months, and the
panel then asks for a new one.

**Sign-in** is OAuth with PKCE in the browser and a loopback address, like Google's. The refresh token is kept in the
Keychain only. What it needs (Spotify's rules, checked 2026-12-12): each person registers their own free app on
Spotify's developer site and pastes its client ID in Settings → Panels; the account that registers it must have
**Premium**, or the API stops working; one such app serves at most **five** listed people, for personal, non-commercial
use; and there is an unpublished request quota. So Underlay cannot ship one shared Spotify sign-in. When the quota is
used up the panel says until when, and asks for nothing before then.

**Branding** (Spotify's design guidelines): the user took its logo and the "Open Spotify" button out of the panel on 2026-12-13. The guidelines ask for the
logo next to Spotify's content, so this is to be decided again before the first release. The link is still in each item's right-click menu. Artwork is shown
whole, with 4 or 8 pt corners: nothing on top of it, no cropping, blur, tint or animation. So the wheel and all controls
stay off it.

**Left out:** friend activity and DJ, which the API does not offer.

### Photos

Added 2026-12-12. What is marked † here and in the next two sections is the builder's choice.

A viewer for the Photos library on this Mac, through Apple's PhotoKit. Looking only: it never changes, deletes, moves or
uploads anything †.

- A grid by date, newest at the bottom as in Photos †, and a list of albums, with Favorites, Videos and Screenshots †.
- A click opens a photo large: zoom, pan, play videos and Live Photos †. While one is open, ← and → go to the previous and
  next photo, since the panel has the focus then; ⌃⌥← / ⌃⌥→ still switch panels, and Esc goes back to the grid †.
- "Show in Photos" opens the Photos app and shows the photo there †. macOS asks once whether Underlay may control Photos
  (Privacy & Security → Automation). Drag a photo out to another app, or copy it †; both take the file at full quality.
- macOS asks once for access and lets the user choose all photos or only some. With only some, the panel says so.
- If the library keeps its originals in iCloud, Photos itself downloads one when it is opened large, copied or dragged out; the
  panel shows the progress. Small previews need no download.

### Clipboard

Added 2026-12-12 at the user's request: everything copied on this Mac, to scroll through, delete from and copy again. What
is marked † is the builder's choice.

- **List:** newest first: text, links, pictures and files †, each with a preview, the time and, where it can be told, the app
  it was copied in †. Copying the same thing again moves it to the top instead of adding it twice †.
- **Copying again:** double-click, Return, ⌘C or the item's button. Every format the item had is kept, so it pastes as it did
  the first time †. Files are kept as references, not copies; one that is gone says so †. Underlay never pastes by itself †.
- **Deleting:** click, ⇧-click, ⌘-click and ⌘A select; Delete removes the selected items at once †. Clear All asks first †.
  Neither touches what is on the system's clipboard at that moment †.
- **When it records:** in every mode, as long as Underlay runs, the panel is on and it isn't paused. Nothing is recorded
  until the user opens the panel and presses Start †. **Pause** is in the panel's header and in Settings and survives a restart;
  what is copied meanwhile is never added later †. With the panel off, nothing looks at the clipboard.
- **Never recorded:** anything marked concealed, transient or auto-generated (`org.nspasteboard.ConcealedType`,
  `TransientType`, `AutoGeneratedType`), which is how password managers mark what they copy. The marks are checked before
  the content is read. **Limit:** a password copied from an app that doesn't mark it can't be told from other text and is
  kept. That is what Pause, Delete and Clear All are for, and the panel says so before Start †.
- **Storage:** only on this Mac, in `~/Library/Application Support/Underlay/Clipboard`, readable by this user only and left out
  of Time Machine †. The content is never sent anywhere and never appears in the log, notifications or the feed. It is not
  encrypted by Underlay †.
- **Cap:** the last 200 items, with a choice from 50 to 1,000 in Settings †, and 500 MB in all †; the oldest go first. A single
  item over 10 MB is left out †. A TIFF is kept as a PNG, which is the same picture in less space, and comes back as both †.
- **Also left out:** what was copied on another device (Universal Clipboard), since reading it would fetch it over the network, and
  files another app has only promised †. The panel says when the last thing copied was left out, but not what it was †.
- **Permission:** macOS has a question for apps that read the clipboard by themselves, but as of macOS 26.6 it is switched off and every
  app may read (checked 2026-12-13). Where it is on, macOS asks every time, unless the user sets the app to Allow under System Settings
  → Privacy & Security → Paste from Other Apps. Underlay is only listed there after the first question. So there, Start causes that question once, and the panel then explains the setting, opens it, and records only
  once it says Allow †, instead of causing a question with every copy. The Permissions page gets a row for it. Noticing *that*
  something was copied needs no permission; macOS has no signal for it, so Underlay looks at a counter twice a second †.

### Journal

One entry per day, beside that day's calendar.

- Left: the day's events and tasks, for looking; a click opens the calendar on that week †. Right: the entry, plain text
  with simple Markdown †. Today is shown first; arrows and a small month calendar go to other days, where days with an
  entry have a dot †.
- It saves by itself while typing. Nothing typed is lost on switching panels or quitting.
- **Files:** one per day, `~/Library/Application Support/Underlay/Journal/2026-12-12.md`, plain text that any editor can
  open, readable by this user only †. That folder is on purpose not in Documents, which iCloud Drive may upload. A button shows
  it in Finder. Changes made by another editor show up.
- Nothing goes to a server: entries are not sent to Google, Claude or anyone, are not in the log or in notifications, and
  the day's events are not copied into the file. (The user's own backups, such as Time Machine, do include it.)
- A day without text has no file; emptying an entry moves its file to the Trash †.
- If another app changed the file while something unsaved was typed, the typed text stays and the other version is kept
  beside it as `2026-12-12 (conflict 1).md`. Text that can't be saved stays in the panel, which keeps trying and says so.
- At midnight the page moves on to the new day, but not before ten minutes without a key †.
- macOS's own Look Up, Translate, Share, Services and Writing Tools are off in the entry, as they can send text away.
  Dictation and the text in the Find field, which macOS shares between apps, belong to macOS and stay as the user set them.
- It works without a Google account and offline; then only the calendar side is empty.

### Calls

Built 2026-12-13, except for the check of what macOS asks before it dials, which needs the user at the Mac.

Recent and missed calls, and starting one.

- **List:** all calls or missed only, with name, number, kind (phone, FaceTime audio or video), direction, time and
  length. Calls from the same person in a row are one line with a count †.
- It reads the call history that macOS keeps on this Mac, opened read-only, which needs Full Disk Access, like Messages.
  Names come from Contacts. Nothing is copied or stored. The format is Apple's own and undocumented, so a macOS
  update can break it; then the list says so and starting calls still works. It also has the iPhone's calls only if the
  iPhone and the Mac share them through the same Apple Account.
- **Starting a call:** one click on a call, or on a person or number typed in the search field †. Underlay hands a
  `facetime:`, `facetime-audio:` or `tel:` link to macOS, which opens FaceTime, or on macOS 26 the Phone app for audio and phone
  calls. Phone calls go through the user's iPhone and need "Calls on Other Devices" to be on there. macOS may ask for
  confirmation before it dials; that is not up to Underlay. FaceTime does ask (macOS 26.6).
- **The window of the call** (asked for 2026-12-13): FaceTime or Phone is over Underlay, which stays in Front, until the user has
  confirmed. Once the call is placed the window is moved past the corner of the screen, and Underlay is in front again. FaceTime shows
  itself again when someone answers, so this is repeated until 5 seconds after that. "Show Window" brings it back. Hiding the app instead is
  only done without Accessibility: macOS then puts some other app to the front (measured; the user saw a browser behind Underlay), and
  Underlay has to take the front back.
- **Video in the tab** (asked for 2026-12-13), off until the user turns it on: ScreenCaptureKit takes the picture of FaceTime's window alone and
  the panel shows it instead of the list. Measured with a window of our own: a window past the corner gives as many different pictures as one in view, a
  hidden app none. No sound, nothing is kept, and it only runs while the Calls tab is on screen. macOS needs Screen Recording for it and shows
  its sign in the menu bar. Not checked yet with a real call.
- **State:** calling, connected with its length, ended. macOS tells Mac apps nothing about calls, so this is judged by which of Apple's
  programs use the sound: FaceTime itself while it rings, `avconferenced` while people talk. Only that is asked for, never the sound. It needs
  macOS 14.2. One real FaceTime video call was measured; phone and audio calls are not checked yet. Only calls started here are followed.
- **Mute and hang up** press FaceTime's own buttons or menu commands through Accessibility, and are offered only while they are found. Its
  window removes the buttons after a few seconds, so hanging up is mostly possible only in the window or in macOS's call banner. Whether the
  menu command for muting works while the window is hidden is not checked yet. It is found by its English name.
- Underlay doesn't answer, carry, record or delete calls.
- **Missed calls** are a notification kind of their own.

- **Incoming calls** (Part 15d, from three calls recorded 2026-12-14: FaceTime answered, an iPhone call answered, FaceTime declined). macOS
  announces both kinds in the same alert of Notification Center (`FACETIME_NOTIFICATION`). Its first item names the app ("FaceTime Video",
  "Phone"), the next one says who calls, and it has the buttons Answer and Decline (FaceTime: pop-up buttons with a menu each). A phone call
  that is answered stays in the alert, with Mute and End; a FaceTime call moves into FaceTime's window and the alert goes away. While the
  Calls tab is turned on and Accessibility is allowed, Underlay reads that alert once a second and, in Front, shows a card at the top with
  the caller and the same buttons, which press the alert's own. Since 2026-12-15, when the user asked to see Underlay's icon and answer from
  Underlay, a ringing call also gets Underlay's own Mac alert (if alerts for calls are on), with Answer and Decline, without a sound; it
  goes away when the call stops ringing. Answer, here or there, opens the Calls tab in Front; a FaceTime call is then followed like one
  started in Underlay (its window kept out of view, its picture in the tab if that is turned on). Settings → Panels → Calls says whether
  Underlay can see incoming calls. A FaceTime call that Underlay doesn't follow (started or answered in FaceTime itself) is noticed from
  FaceTime's use of the sound, every two seconds while the Calls tab is on; the card then offers Bring into Underlay, which follows it the
  same way. It is offered, not done by itself, so that FaceTime's window never vanishes unasked. If a press changes nothing within a second, the card says to use the alert, and a menu the press opened is closed. Nothing of
  it is kept or logged. Translucent shows no card: clicks go through it, and macOS's alert is there. **Still to be tried on a real call:**
  that pressing FaceTime's pop-up buttons answers instead of opening their menu, and the exact text of the alert's second item, from which
  the caller's name is taken (the part before the first comma that isn't the app's name).
### Files

Asked for 2026-12-13: recent and pinned files and folders, with quick search. What is marked † is the builder's choice.

- **Pinned** files and folders are at the top, in the order they were added. They are pinned with a drop onto the tab, with the pin button or
  in the right-click menu, and are found again after they were moved or renamed †.
- **Recent:** what was opened in the last 30 days, newest first, as Spotlight knows it †. Nothing is read from the files and no list of them is
  saved, so macOS has no permission to ask for †.
- **Search** is by name, in the home folder and iCloud Drive, from two letters on †. Several words must all be in the name. What starts with
  the text comes first, then what was used last. What was opened before appears first, the rest a moment later.
- **Left out** †: the Library folder, hidden files, apps, the insides of packages, and folders such as `node_modules`.
- A click or Return opens the file in its app and goes to Translucent; a folder opens in Finder. The menu also has Show in Finder, Copy Path,
  and Open in VS Code for folders †. A file can be dragged out into another app †.

### Weather

Asked for 2026-12-13: today and the next few days at a glance. What is marked † is the builder's choice.

- **Source:** [Open-Meteo](https://open-meteo.com) †. It needs no account or key and is free for apps without ads or subscriptions (checked 2026-12-13: at most
  10,000 requests a day per address, and a visible link to it). Apple's own weather service needs a paid developer signature.
- **Place:** where the Mac is, asked for 2026-12-14, after one click on "Use My Location" †, or a city the user looks up. Apple looks up the name of the place. Open-Meteo gets the typed
  name or the position to two decimals, about a kilometer, and, as with every request, the Mac's internet address; no more than that is saved either. Its server logs, which can hold
  positions, are deleted after 90 days. Nothing is sent before the user chooses one of the two.
- **The credit stays:** Open-Meteo's licence (CC BY 4.0) says "You must include a link next to any location Open-Meteo data are displayed" (checked 2026-12-14).
- **The tab:** now (temperature, what it feels like, wind, humidity), the next 24 hours, and seven days with their lowest and highest temperatures and the
  chance of rain. Times are the place's own. Units follow System Settings → Language & Region †.
- **Fresh:** every 30 minutes while it is on screen †. If that fails, the last forecast stays with its time and the reason.
- It is a calm tab, so Translucent can show it. In Front the season lies on its glass card, as on the Spotify player.

### GitHub

Asked for 2026-12-13: my pull requests, issues and build checks. What is marked † is the builder's choice.

- **Source:** GitHub's own command line tool `gh` † with the sign-in it already has. Underlay sees no token and stores none. Without `gh`, or signed out of it, the tab
  says which command helps.
- **The tab** lists, newest change first: pull requests that wait for the user's review, the user's open pull requests (draft, approved or changes requested, and whether
  their checks pass), builds †, and open issues the user opened or is assigned to. Builds are the latest commit on the main branch of the repositories pushed to last,
  if it has checks; failed ones come first.
- **Only reading:** Underlay changes nothing on GitHub.
- **The whole website** is the second part of the tab, asked for 2026-12-14, like Claude Duet. It has its own sign-in, apart from `gh` †.
- **A click** in the overview opens the page in that second part †; a right-click offers the user's browser.
- **Fresh:** every two minutes while it is on screen †, with one request. One that fails is asked again after 15 seconds †; then the last answer stays, with the reason.

### Quick Capture

Asked for 2026-12-13: a shortcut to jot down a note or a task from anywhere. What is marked † is the builder's choice.

- **Not a tab** †: a small window in the middle of the screen, over every app and in every mode, like the search palette. ⌃⌥N † opens it, and closes it again. The
  shortcut can be changed in Settings, and the menu bar menu has "Quick Capture".
- **Return** saves and closes, ⇧Return starts a new line, ⇥ changes between Note and Task †. It opens with the one used last.
- **A note** goes to General notes. **A task** goes to Google Tasks: its first line is the title and the rest its notes; its day is today unless another of
  the next seven is chosen, and its list the one used last †.
- **Nothing typed gets lost:** Esc, or a click beside it, closes the window but keeps the text for the next time, until Underlay quits. The window closes by itself
  only once the note or task is saved. If saving fails, the text stays, with the reason.
- Without Google Tasks (signed out, or no permission), Task says what is missing and Return does nothing.

### Habits

Asked for 2026-12-13: a few daily ones, with ticks and streaks. What is marked † is the builder's choice.

- **A row per habit:** a circle to tick for today, the name, the days before †, and the streak. A day that was forgotten can be ticked later in its row †. In a wide window
  there are 14 days, else 7. The weekdays have two letters, and each day its date.
- **History**, asked for 2026-12-14: the arrow of a row opens a year, with a column for each week †, and how many days it was done, the longest streak, and the share of all days since the
  first one †. The years before can be leafed through.
- **Streak:** the days in a row up to today. Until today is ticked, it counts up to yesterday, so that it doesn't look lost in the morning †.
- **Keys:** 1 to 8 tick a habit for today †. Return starts a new one.
- **Changing:** a right-click renames, moves or deletes. Deleting can be undone until the tab is left †.
- **No reminders** †. It has been a calm tab since 2026-12-14, when the user asked for it in Translucent.
- **Data:** `~/Library/Application Support/Underlay/habits.json`, only on this Mac. If that file can't be read, it is left alone, and nothing can be ticked until it is repaired or gone.

### Screen Time

Asked for 2026-12-13: time per app today. What is marked † is the builder's choice.

- **Underlay counts itself** †, from the moment the user clicks Start, also while the tab is closed. macOS's own Screen Time data would need Full Disk Access and has no documented format.
- **What counts:** the app in front, while someone is there. After two minutes without a key or the pointer moving it stops, unless something keeps the screen on, such as a
  film. Sleep, the lock screen and the screen saver don't count.
- **The tab:** the total of today, yesterday's for comparison †, and the apps of today with a bar and their time, the longest first. Apps under a minute are left out †.
- **Data:** `~/Library/Application Support/Underlay/screen-time.json`: only today and yesterday †, only the apps and their seconds, no window titles, only on this Mac. "Stop"
  ends the counting and deletes it. Turning the tab off in Settings pauses it.

### News

Asked for 2026-12-13: a small, short list of top headlines from sources the user picks, refreshed a few times a day, without endless scrolling. A click opens the
story. It is hidden during the work rounds of the focus timer. Changed 2026-12-14, as asked for: topics, a longer list, and stories that open in the tab. What is marked † is the
builder's choice.

- **Sources** are news feeds (RSS, RDF or Atom). Twelve known ones are offered †, and any other can be added by its address, or by the address of a web page that
  names its feed †. Until the user picks something, nothing is loaded.
- **Topics:** ten †, such as World, Technology and Science, each with two to four sources whose stories are mixed. Up to twelve topics and sources together †.
- **The list:** "All" shows a few headlines of each topic and source, fewer the more there are †; "More", or its name at the top, shows all of one. Titles, sources and times only, no pictures.
- **Fresh:** every four hours †, only while the tab is on screen, or with the reload button. If a source doesn't answer, its last headlines stay, with the reason.
- **Opening:** in the News tab itself, with "Headlines" to go back; also ⌘[ and Esc †. A right-click offers the user's own browser.
- **During a work round** its icon leaves the row and the arrow keys skip it. Where it is still chosen, such as on the wheel, it says that it is back in the break, and it
  loads nothing. The wheel keeps its place.
- **Data:** the chosen sources are in Underlay's settings. Each source's server sees a request from this Mac, as from any feed reader.

### Focus Timer

Asked for 2026-12-13: work and break rounds, and a separate **Focus** state during the work rounds. What is marked † is the builder's choice.

- **Rounds:** 25 minutes of work, 5 of break, and 15 after every fourth round †. All four numbers can be changed in Settings → Panels.
- **The tab** shows a ring with the time left, the round, and buttons to start, pause, skip and end. Space starts and pauses †. Below it, the
  rounds and minutes of today; nothing older is kept †. One bar for each round fills up †, and before the first one its length can be chosen there †.
- **Skip** counts the round, so that it goes on to the next one.
- **Going on by itself:** a break starts when the work ends, but the next round waits for a click †. Both can be changed. If the Mac slept past
  the end, nothing starts by itself †.
- **Focus state:** while a work round runs, the badges on the tabs and the bell are hidden, no Mac alert appears, and News is hidden too. Notices
  are still listed under the bell. Everything is back in the breaks, at the end, and while the round is paused †. The alert at the end of the
  round says how many alerts were held back †, so that a missed call doesn't go unnoticed.
- **The end** of a round or a break is a Mac alert with a sound, also while the tab is on screen †. It isn't listed under the bell †.
- **It goes on** without the panel being open and while Underlay is closed: only the time it ends at is saved †.
- It is a calm tab, so Translucent can show it: the ring and the round, without buttons.

### Clock

Asked for 2026-12-14 ("clock tab"), right after asking for more tabs in Translucent.

- **Here:** the time, very large, in the 12- or 24-hour clock from Settings → Appearance, with AM or PM and the seconds small beside it, and the
  date below. Seconds only in Front; Translucent changes once a minute, without the seconds or the ＋ button.
- **Other places:** glass cards with the city, its time, "Tomorrow" or "Yesterday" when its date differs, how many hours it is ahead or
  behind, and a sun from 6 to 18 there, else a moon. ＋ or Return opens a field that finds cities by their time zone's name; Return takes the
  first. Right-click removes one. They are saved in Underlay's settings (`clockCities`), only time zone names. The demo has London, Tokyo and
  Los Angeles.
- It is a calm tab. In the default order it comes right after Notes.

## Notifications

Added 2026-12-12 at the user's request; built after the panels are merged. What is marked † is the builder's choice.

Underlay makes its own notifications from what its panels see. It can't read other apps' notifications.

| Kind | When | Kind | Feed | Mac alert |
|---|---|---|---|---|
| Calendar and Tasks | An event starts soon (10 minutes before, can be changed †; not for all-day or declined events †). Tasks due today, once a day as one entry †. | on | on | on |
| Messages | A new text arrives | on | on | on |
| Calls | A call was missed | on | on | on † |
| Terminal | A command that ran for 30 seconds or longer † ends, unless its tab is on screen † | on | on | on |
| Claude | A session finishes or waits for the user | on | on | on |
| Spotify | The song changes | **off** | on | off † |

- **A song's cover** (asked for 2026-12-15: "can they also have song art as well in notification somehow"): the Mac alert for a song carries its
  cover, as the picture at its side. Spotify's broadcast has no cover, so Underlay asks the Spotify app for the song, but only if the user has
  already let it (the Spotify tab asks): an alert never makes macOS ask. It must be the song of the alert, by name; the cover comes from
  Spotify's https address, at most 5 MB, written unchanged to a file named for its kind, which macOS moves into its own storage. The alert
  waits for it at most 2 seconds, and goes without it otherwise. Spotify's artwork rules ask for it whole and untouched: the bytes are not
  changed, and macOS shows the square cover as it is.
- **Clay on every alert** (asked for 2026-12-15: "Notifications should show Clay"), **taken out 2026-12-16** with every icon picture
  (the user: remove them "until new art made in Rive is ready"): the app icon is macOS's default, the menu bar shows the calendar symbol,
  and alerts carry no picture but a song's cover. The old app icon, round face, favicons and menu bar glyphs are in git history, in the
  commit before the one that removed them (`Assets/Clay/icons`, `Assets/Clay/menubar`, `Sources/Underlay/Support/AppIcon.icns`,
  `ClayFace.swift`). **Then his character art too (2026-12-16):** the still pictures, the Rive kit with its rough `.riv`, the rig and
  the reference sheets left `Assets/Clay` (in git history at a2f3192), with the two scripts that worked on them; Underlay draws a plain
  gray rounded shape in his place in the window's corner (glass in Translucent) until the Rive art is ready. Mold is left as it was.
  A `clay.riv` in Clay's folder or at `Assets/Clay/rive/clay.riv` still plays over it. When the Rive art is ready, the face went to the alert as a copy in the temporary folder, since macOS moves an
  attached file into its own storage. Seasonal faces †.

- **Settings:** a page of its own, Notifications †. Each kind has a switch, and below it separate toggles for the feed and
  for Mac alerts. A kind whose panel does not exist yet or is turned off is not offered †.
- **Only Underlay's alerts:** the user wants these instead of the original apps', so Mac alerts for Calendar and Messages
  start on (changed 2026-12-12; they were to start off). He turns off the original apps' own alerts himself under System
  Settings → Notifications. The page explains this, has a button that opens it, and says that both alert until then.
  Underlay never changes that setting itself.
- **What that means:** with the original alerts off, nothing announces a text or an event while Underlay is not running,
  is signed out or lacks Full Disk Access. So the page recommends launching at login, shows per kind whether it
  works right now, and says what is missing †. A kind that stops working says so in the feed and as an alert †.
- **Feed:** a bell beside the panel icons with the number of new entries † opens a list, newest first. A click opens the
  panel, and where possible the event, tab, session or conversation. Entries can be cleared one by one or all together.
  A gear next to the bell opens Settings on the page shown last.
- The feed lives in memory and ends with Underlay †, so no message text is stored. Journal entries never appear in it. A Mac alert does put its text into
  macOS's own Notification Center; the page says so next to the Messages toggle †.
- macOS asks once for permission, when the first Mac alert is due or a toggle is switched on †. If it was refused, the page
  says so and links to System Settings.
- Nothing is announced twice, nothing that happened before Underlay started, and nothing while the same thing is already on
  screen in Front †.
- Each panel reports what it sees through one small interface; the feed and the alerts know nothing about the panels.
- Tried 2026-12-12 with a small test app: macOS accepts alerts from an app without an Apple signature, and the permission
  outlives an update.

### Controls

Asked for 2026-12-15: "is it not possible to do natively and has to be shortcuts?", "yes i meant deeper system settings", and whether the tab should
show when Underlay isn't connected. A tab of its own (switch.2, blue), on by default, that needs no internet.

- **Switches** (tiles as in Control Center): Wi-Fi (CoreWLAN), Bluetooth (IOBluetooth's own preference functions, private; asks for
  Bluetooth at the first click), Dark Mode (System Events), Night Shift (CoreBrightness, private), Keep Awake (a power assertion that keeps the
  display on until turned off or Underlay quits) and Focus, a link: macOS lets only Control Center and System Settings turn a Focus on.
- **Display:** brightness of the built-in display (DisplayServices, private); the size things look like, one choice per size, sharp modes
  first. A new size goes back after 15 seconds unless kept, as a size the display can't show would leave nothing to click.
- **Sound:** volume and mute, the output and the input (Core Audio).
- **Batteries and storage:** read only: this Mac's (IOKit), the startup disk's free space for important use, and every connected Bluetooth
  accessory that tells its battery: AirPods (left, right, case), other headphones, a Magic Mouse, Keyboard or Trackpad. They come from
  `system_profiler SPBluetoothDataType -json`, Apple's own tool (0.1 s), run without Underlay's permissions every 30 s while the tab is open.
  Asked for 2026-12-15 ("battery for you know like apple ecosystem stuff"). An iPhone, iPad or Apple Watch can't be shown: macOS tells only its
  own Batteries widget about them, through no part an app may use. Read on the user's Mac: AirPods with all three. A Magic accessory wasn't
  connected, so its key (`device_batteryLevelMain`) is from Apple's tool as documented elsewhere, not seen here.
- **When a macOS update breaks a private route** (asked 2026-12-15: "can you also try to make it not break after a macOS update?"): Bluetooth,
  Night Shift and brightness are read back after each change (3 s, 1 s, 0.8 s). A change that didn't happen, or a function that's gone, marks
  the route as failed for this version of macOS (kept in Underlay's settings with the version), and then: Bluetooth and Night Shift become links
  to System Settings → Bluetooth and → Displays, and the brightness slider becomes two buttons that press the brightness keys (posted as the keys
  are, so it needs Accessibility, which Underlay already has for calls). Brightness only counts as failed when the display stayed exactly where
  it was, as the Mac adjusts it by itself. After the next macOS update every route is tried again. Dark mode and the Dock go through System
  Events and Wi-Fi through CoreWLAN, which Apple supports. Tried in the demo with the three routes reporting nothing; not tried on the user's Mac,
  as that would change its settings: the brightness keys especially.
- **Dock:** size, magnification, auto-hide, position and the minimize effect, through System Events' dock preferences, which the Dock follows at
  once. The script holds only numbers and fixed words.
- **Hot corners:** a small screen with a menu in each corner; written to the Dock's preferences, then the Dock is restarted (it keeps nothing).
- **Finder:** hidden files, all extensions, path bar, status bar; Finder is asked to quit and opened again only when the user clicks Restart
  Finder, as a forced quit would stop a copy.
- **Screenshots:** folder, format, thumbnail, window shadow; the screenshot tool reads them each time.
- **Keyboard and trackpad:** key repeat and its delay in System Settings' own steps, tap to click, natural scrolling, tracking speed. macOS reads
  them at login, and the tab says so.
- **Only in System Settings:** links to Privacy & Security, FileVault, Apple Account, Software Update, Notifications, Users & Groups, Touch ID &
  Password, Lock Screen, Network, Sharing, Login Items, Time Machine, Internet Accounts, Appearance (accent color) and Desktop & Dock (Stage
  Manager, widgets). macOS keeps these from other apps.
- **Offline:** while the Mac has no internet, tabs that need it (Gmail, Slack, Drive, Maps, Browser, GitHub, Weather, News, Spotify, Claude)
  show a card at the bottom: Turn On Wi-Fi when it is off, and Controls.
- The demo has a made-up Mac: nothing in it changes this one.
- Not yet tried on the user's Mac: every change. Only reading was tried, on 2026-12-15 (macOS 26.6): Wi-Fi, Bluetooth, brightness, volume, the
  display modes and the Dock's preferences were read, and the private functions were found.

## Seasonal decorations

Added 2026-12-12 at the user's request: small drawn scenes on top of the panel tabs.

| Season | Scene |
|---|---|
| Winter | Snowmen standing on the tabs, a string of Christmas lights that twinkle slowly, snowflakes, now and then a snowball that rolls across and grows |
| Spring | Light rain, puddles with rings where drops land, leaves and flowers that grow along the tabs |
| Summer | A sun by day and fireflies in the evening, grass, now and then a beach ball that rolls across |
| Fall | Falling leaves that gather in small piles, pumpkins that glow in the evening, now and then an acorn that rolls across |

- **Where** (2026-12-13, at the user's request: only inside Underlay's own window, after a first try across the whole screen): what lies
  or hangs, such as snow and a string of lights, rests on the top edge of the row of tabs. What stands, such as snowmen, trees, pumpkins and
  flowers, is on the bottom edge of the window. Both have room of their own, 14 points at the top and 28 at the bottom, so the panel between them
  is never covered. A few pieces fall faintly behind the panel's content. With only one panel turned on there are no tabs, and the
  top strip is gone; with decorations off, both are.
- **Never in the way:** it takes no clicks, the window's drag handle works as before, and VoiceOver skips it.
- **On the window's top edge** (asked for 2026-12-14: small and quiet): a few things rest on the top edge of the whole window, standing
  still: low heaps of snow with an icicle or two in winter, blossoms with a leaf in spring, drops of dew that catch the sun in summer,
  fallen leaves in fall. About one every 150 to 190 points, never on the round corners. The glass starts 7 points lower to give them room,
  only in Front and only while decorations are on.
- **When it moves:** the tabs are only visible in Front, so that is the only mode with decorations. In Translucent and
  Invisible nothing is drawn and no timer runs. It also stops while the display sleeps. With Reduce Motion or Low Power
  Mode on, the scene stands still. Few pieces, slow movement, 12 to 15 pictures a second; macOS moves
  the falling pieces by itself.
- **Season:** from the date, by whole months: winter December to February, spring March to May, summer June to August, fall
  September to November. Swapped if the Mac's region lies south of the equator. It changes at midnight without a restart.
- **Setting:** Appearance → Seasonal decorations: Follow the date (default), Winter, Spring, Summer, Fall, Off.
- Everything is drawn by Underlay in code, so there are no pictures to license, and it fits light and dark.

## The look of Front

Asked for 2026-12-14: prettier and more stylish in every tab, still glass, bolder text and lines, more color.

- **Colors of the season:** three soft lights glow through Front's glass, in the colors of the season shown (or of today's, with
  decorations off): winter ice blue, indigo and violet; spring mint, pink and lilac; summer amber, coral and teal; fall orange, red and
  plum. They are fainter in light mode and gone with Reduce Transparency.
- **The band and its line:** the band at the top fades downward, and the line below it is a hairline in the season's colors, without
  a glow (2026-12-15). A thin rim, brighter at the top, runs around the window.
- **Type** (replaced 2026-12-16, see below): panel titles are 20-point bold rounded; weekday names bold; day numbers rounded. Today's name and date are in the color of today, on a small piece of glass of that color (2026-12-14: the user found the disc of build 184 generic).
- **Tabs** (2026-12-15, replaced 2026-12-16, see below: the user liked the row but found its style generic): the row lies on a flat strip a shade off the band. Each
  tab has a color of its own (Calendar red, Journal ink blue, Notes amber, Focus tomato, Habits green, Claude clay, Clock brass, News
  red, and so on); the chosen tab shows its icon filled, in that color, on a flat chip of it, as macOS's own sidebars do. No gradient,
  no glow.
- **Each tab its own look** (asked for 2026-12-15: Claude, Notes, Habits, Clock, Journal and News were all "just white text"):
  - Claude: like Claude's own app. With no messages, a greeting in a serif ("Good evening, Chris", from the Mac's user name) with a
    burst of rays in clay, over a large box to write in; the model menu and a clay send button are inside the box, and four ways to
    begin (Explain code, Write, Think it through, Plan my day) below it fill in the start of a message. After the first message the
    same box moves to the bottom, so it keeps the keyboard.
  - Notes: an empty list shows three paper slips and a New Note button; Habits shows a week filling up and five habits to add with
    a click.
  - Clock: the time very large in SF's compressed width, the hours plain and the minutes in brass, with no colon between them. In Front the
    minutes are a faint brass figure that fills from its foot to its top as the minute passes, so the seconds show as a level. The day under it
    in the expanded width. Each city has a small dial, cream by day and dark blue by night, and its time in the same compressed face. (The user
    liked the large figures but found them plain, then asked for "some modern stylization"; a dial in their place and a brass colon with a
    ruler of ticks came before.)
  - Journal and News are set in the system's serif, New York: the journal's text and the day's name, the news' section names with a
    red rule under them, and the headlines. During a work round News shows a folded paper.
  - Focus: the ring is tomato red. A work round's label has a dot, filled while it runs, instead of a target; today's rounds are
    tally marks.
- **Cards:** notes, habits, weather, calls, the news sources, message attachments and the fields to type in are all the same kind of
  glass: lit from above, a thin rim, a soft shadow. Events are glass chips in their calendar's color.

## One look in every tab (2026-12-16)

Asked for 2026-12-16: clean up what looked made in a hurry, with type worth paying for, the same in every tab.

- **Type** (`Views/Typography.swift`): one family, SF Pro, in a fixed scale: tab title 20 semibold, empty-tab line 17 semibold, heading 15
  semibold, row title 13 medium, text 13, second line 12, small print 11. Nothing is smaller than 11 (before, 10-point gray text was in 66
  places). No rounded design anywhere outside Mold. New York only for long text that is read: a journal entry and a headline. Large figures
  (a time, a temperature, a total, a day number) are SF Pro light with digits of one width; the Clock keeps its compressed figures, but its
  date and cities are plain SF Pro.
- **Tabs:** every icon of the bar is gray and the same size; the tab on screen is the text color on a gray chip. No tab colors and no filled
  symbols in the bar: before, a tab looked chosen in 28 different colors, and filled only if its symbol had a filled form. Tab colors stay
  inside the tabs, as their accents. Claude's icon is an asterisk, Calculator's plus and minus, Mold's a cube, Focus's a stopwatch (the
  timer symbol has a loose dot that looked like a badge).
- **Header:** what is left of the tab buttons in the top bar (‹ Today ›, +, System Settings, the menus) is one style everywhere: 13 points,
  gray, the text color while the pointer is on it (`HeaderButtonStyle`).
- **Mold** is no longer in the row of tabs: its cube is a button of its own beside the bell, Settings and the handle, in Front and in the
  slide-out panel; ← → pass it by. Its screen stays as it was until its design comes from Figma.
- **Layout:** lists are at most 880 points wide, text to read 680, cards side by side 1120 (before, each tab had its own: 960, 860, 820, 720
  and others), in the middle of the window. For a day they started at the left edge of the title instead; after trying it, the user found
  that off center, so they are in the middle again. Weather has the days in a column of their own beside the weather now and the hours when the window is wide.
- **Calls:** a call started or answered in Underlay fills the Calls tab: a monogram, the name, the time, and round buttons for Mute, Video
  Here, FaceTime or Phone, and End. The call is still FaceTime's or Phone's: macOS has no way for another app to carry the sound or camera of
  a phone or FaceTime call (CallKit on the Mac is only for an app's own internet calls), so the buttons press FaceTime's through
  Accessibility, and the picture is FaceTime's window, copied with Screen Recording. A phone call answered from the call card keeps that card.
  After trying it: the screen sits in the middle of the tab; the tab is back to the list 1.5 s after the call ends (it waited 3 s of silence,
  then 6 s more, and a call nobody answered waited the full 2 minutes): Underlay's End ends it at once, and so do FaceTime's or Phone's End
  button going away and the app quitting. The FaceTime button brings only the call's own app to the front, after its window is back on the
  screen (it brought every call app, so Phone covered FaceTime). In Video Here, FaceTime's name bar and buttons are found through
  Accessibility, its self-view tile is covered by Underlay's own camera picture (the Camera permission, asked at that click).
  After trying that: cutting off the bands cut off video too, so the whole picture shows and each group of FaceTime's controls gets a
  frosted patch over it, refreshed every 0.4 s. The picture was blurred: FaceTime's window was small and blown up to the tab (FaceTime draws
  the picture, and asks the other side for it, at its window's size), the cut made it larger still, the copy asked for 2 pixels a point on
  any screen with "automatic" resolution, and the pictures went through the main thread. Now FaceTime's window in the corner is made as large
  as the picture's space in the tab and gets its size back after the call, the copy takes the screen's own pixels at the best resolution up to
  60 times a second, and the pictures go straight to the layer from the stream's queue. End sometimes did nothing: FaceTime's End button is in
  its window only while its controls show, which they don't with the pointer away from the window, and neither FaceTime nor Phone has End in
  its menus (looked on macOS 26.6). Underlay's End was then gray, or pressed nothing; and since End also ended the call in Underlay at once,
  the tab went back to the list while the call went on, out of sight in the corner. Now End is always on; without the button, Underlay closes
  the call's window (only the one it put in the corner, or the app's only one), listens for up to 3 s that the call stopped, and otherwise
  brings FaceTime to the front and says to end it there. The call is over in Underlay only once it is over in FaceTime, and its window always
  comes back from the corner.
- **No glow:** Focus lost the glow behind its ring, the gradient on it and the colored shadow under its button.

## Settings

One window with six pages (a seventh, Notifications, comes with that part; Permissions has gained Photos and the clipboard, and gains Contacts), replacing today's Calendars and Settings windows:
**Account** (Google account, sign out, calendars), **Appearance** (light/dark/match, slider, 12/24-hour, week start, seasonal decorations),
**Shortcuts** (⌥⌘K and both panel pairs, with a warning if a shortcut is taken), **Panels** (on/off, order),
**Permissions** (Full Disk Access, Accessibility, Photos and clipboard state, with a button that opens each), **General** (launch at login,
check for updates).

**Light or dark** (2026-12-14: the user couldn't find it): the first row of Appearance, buttons side by side, Match macOS, Match wallpaper,
Light and Dark; the same are in the menu bar under Light or Dark.

**Match wallpaper** (asked for 2026-12-14): Underlay looks at the part of the wallpaper behind its window, in a copy 160 pixels wide, and keeps
only its brightness and colors. Light or dark follows how bright it is; Front's three lights take its three strongest hues, made bright enough
to glow (neighbors of one hue if it has only one; the season's colors if it has none, like a gray picture). It looks again on another desktop,
another display, when the window moves and every half minute. A wallpaper that isn't a picture, such as a moving one, counts as Match macOS.

**Look** (asked for 2026-12-13: like Front, but readable and easy to use):

- The same surface as Front: blur, tint, a band along the top with a line below it. The tint is a little firmer than Front's, because this
  window is all text and often lies over the calendar, but what is behind it can still be seen, blurred.
- The band has the page's name and moves the window. macOS's own close button, shadow and rounded corners stay.
- The chosen page at the left looks like the chosen tab in Front: the accent color, with white text.
- Switches, menus, sliders and fields stay macOS's own, in see-through groups, so everything works as before, with the keyboard and
  VoiceOver too. It follows light and dark. With macOS's Reduce Transparency it is solid.
- Measured over a white, a black and a busy background, light and dark: normal text at least 7:1, explanations at least 4.5:1.
- Only Settings for now. The surface is a part of its own, so the tab switcher uses it too.

*Considered and not chosen:* drawing every control ourselves. It would look more special, but be harder to use and to keep right. Showing Settings
inside the overlay: it would cover the panel whose settings you are changing.

## Clay, the assistant

Asked for 2026-12-15. Plan only; nothing is built. What the user decided comes first; what is marked † is proposed and not yet approved.

**Decided:** an AI agent that is **not a tab**. It is reached quickly and in a modern way: by tapping Clay, Underlay's mole, or a small
circle with Clay's face that is always within reach, and by a keyboard shortcut.

**Proposed †**

- **Three ways in, one card:**
  - **Clay himself:** in Front he sits at the bottom edge of the window, in the strip the seasonal decorations stand on, half out of his
    hole. A click on him opens the card.
  - **The circle:** a round button about 36 points wide with Clay's face. It floats at an edge of the screen in every mode, so it can still
    be reached when Front is closed. It can be dragged along the edges, snaps to them, and stays out of the way of the Dock and the menu bar. In
    Translucent it is the only part of Underlay that takes clicks. Settings can hide it; then Clay in Front and the shortcut remain.
  - **Shortcut:** ⌥⌘J, next to ⌥⌘K. It is also the JavaScript console in Chrome and Safari, so it can be changed in Settings → Shortcuts,
    which warns when a shortcut is taken. The menu bar item gets "Ask Clay…" too.
- **The card:** see-through glass like the tab switcher, opening beside the circle (or above Clay in Front). The cursor is in its field, so
  you just type. Return asks; Esc closes the card and leaves everything as it was, the keyboard included. The answer streams in the card.
  A short history stays until it is cleared, and "Continue in the Claude tab" moves a long conversation there.
- **What it can do:** Underlay's own actions: open a tab, add an event or a task, write a note, start a focus round, play or pause Spotify,
  look something up in the calendar, a message thread or the clipboard history. These are exposed to the agent as tools of Underlay's own. Anything
  that sends (a message, an email), calls someone, deletes or spends money is shown first and waits for a click. It cannot run commands; the
  Terminal and Claude tabs are for that.
- **What it sees:** only what is asked, plus which tab is on screen. No screen reading and no message content unless the question needs it,
  and then only the thread it needs. Nothing is kept beyond the card's short history.
- **Where the thinking happens** (decided 2026-12-15): two steps, and never a server of Underlay's.
  - **Simple choices on the Mac,** with Apple's on-device model (the Foundation Models framework of macOS 26): which of Underlay's actions a
    request means, filling in its parts ("lunch with Sam Friday at noon" into an event), short answers about what is on screen. Free of cost,
    works offline, and nothing leaves the Mac. On a Mac without Apple Intelligence, everything goes to the second step.
  - **Harder ones with Claude, on the user's own key:** anything the on-device model is unsure of or can't do (several steps, writing, a
    question about the world). **Claude Haiku 5.5** (`claude-haiku-5-5`) by default, **Claude Sonnet 5.5** (`claude-sonnet-5-5`) for hard ones:
    planning several actions, a long text, or when Haiku's answer asks for a step it can't take. The user pastes their own Anthropic API key in
    Settings; it is kept in the Keychain and sent only to `api.anthropic.com`. **No key of the developer's ever ships in the app** or in its
    repository (`scripts/security-check.sh` already looks for `sk-ant-` keys). Without a key, Clay does only what runs on the Mac and says so.
  - The card says which step answered, with a small Mac or Claude mark, and Settings can keep everything on the Mac.
  - Underlay's actions are tools in both steps; the rules of "What it can do" hold for both.
  - This is separate from the Claude tab, which keeps using the user's own `claude` command and Claude Duet's web page (checked 2026-12-15:
    it has no API key of its own and calls no API itself).
- **Pro** (decided 2026-12-15): the agent is part of Pro, which comes after the launch (see Free and Pro). Until then it is not offered.
- **Clay's moods:** the rig's poses show the state: listening while the card is open, thinking while the answer comes, a nod when an action is
  done, a raised paw when it waits for a click. With Reduce Motion they are stills. VoiceOver reads the card, not the poses.

*Considered and not chosen:* a tab of its own (asked against: it should not cost a tab switch); a notch or menu bar dropdown only (it can't be
reached by pointer from the middle of the screen as easily as a circle at the edge).

## First launch with Clay

Asked for 2026-12-15. Plan only. What the user decided comes first; † is proposed.

**Decided:** after someone downloads Underlay from the landing page, Clay introduces himself ("I'm Clayton, Clay for short") and walks them
through the app, asking for each permission when its tab comes up.

**Proposed †**

- **Before Clay can appear:** until Underlay is signed and notarized (see Distribution), macOS blocks the first launch and needs "Open
  Anyway". The landing page shows that step with pictures, next to the download button, since Clay can't help with it.
- **First, which tabs:** after hello, Clay asks which tabs the person wants, as a grid of their icons with the order from Panels and keys.
  Tabs left out are turned off, and the tour skips them, so no permission is asked for a tab nobody uses.
- **The tour:** Clay opens Front with ⌥⌘K, then shows the three modes, ← and →, the wheel (⌥⇥) and the circle or shortcut for himself.
  Then he goes through the chosen tabs in order, one short sentence each, while the real tab shows behind him.
- **Permissions when their tab comes up**, never all at the start. Clay says in one sentence why the tab needs it, with Allow and Not now:
  Google sign-in at Calendar, Full Disk Access at Messages (and Calls), Automation for Messages and Spotify, Contacts at Calls, Photos at
  Photos, clipboard access at Clipboard, Accessibility where Front needs it, and Mac alerts at the end, with the bell. The list is taken from
  Settings → Permissions when this is built, so it stays complete.
  - For Full Disk Access and Accessibility, which macOS only grants in System Settings, Clay opens the right page, points to the switch, and
    goes on by himself when he notices it is on.
  - Not now is always fine: the tab works without it as far as it can and says what is missing, as it does today. Clay never asks twice in a row.
- **Leaving and coming back:** Skip is on every step. The tour remembers where it stopped, and "Meet Clay again" in the menu bar starts it
  over. It should take about two to three minutes with every tab.
- **After an unsigned update** drops permissions (see Distribution), Clay asks again only for those that were lost, in one short round.
- **Ends with the agent:** "Tap me or press ⌥⌘J any time."

**Needs first:** the landing page (not in the plans yet) and Clay's rig working in the app.

*Considered and not chosen:* macOS's usual row of permission prompts at first launch: they come without a reason, and people deny what they
don't understand.

## Distribution

Nothing personal is hard-coded, and every outside tool is found at run time. Signing and Google verification stay
out for now, which has these effects until they are done:

- Downloads need "Open Anyway" in System Settings, and the main Homebrew repository will not take the app.
- Each update can drop Full Disk Access and Accessibility. So Sparkle is built last, and automatic
  updates should be switched on together with signing.
- Each person needs their own Google client file.

## Add-on marketplace (after the first public release)

Asked for 2026-12-15; it was not in the plans before. Plan only. What the user decided comes first; † is proposed.

**Decided:** after the first public release, a marketplace with three kinds of add-ons:

1. **Themes and seasonal decorations.**
2. **New tabs made by other people,** with a review step and limits on what they can reach.
3. **Shared layouts.** If a shared layout includes Pro tabs, a free user sees a locked tile for each one that previews it.

**Proposed †**

- **Themes and decorations** are data, not code: the tab colors, Front's three lights, the glass tint, and a scene for the top and bottom
  strips. Today's decorations are drawn in code, so a theme needs a format for scenes: a few kinds of pieces (falls, rests, stands, rolls by)
  with pictures, or Rive files once Clay's rig shows they load reliably. The rules of Seasonal decorations still hold: never in the way,
  still with Reduce Motion, off outside Front.
- **Tabs by others** run as web content in a process of their own, like the Gmail tab, never as code loaded into Underlay. Each one comes with
  a list of what it reaches, shown before it is installed:
  - the internet addresses it may load;
  - which of Underlay's own data it may read or change (the calendar, tasks, notes), each asked for when first used;
  - its own storage.

  It never gets Full Disk Access, Accessibility, Automation, the clipboard history, messages or calls, and cannot run commands. This holds to
  "Nobody else gets Underlay's permissions" (Messages).
- **Review:** each tab and each update is checked by a program (the list against what the code does) and then by a person before it is listed.
  Listed tabs are signed by the marketplace. A tab found to misbehave can be turned off on every Mac, and its users are told why.
- **Shared layouts** hold which tabs are on, their order, the wheel's pins, the theme and the Appearance choices. They never hold accounts,
  sign-ins, tokens or anything written in a tab. Installing one shows it first, and the old layout is kept for one-click undo.
- **Pro tabs in a layout:** for a free user, each Pro tab is a locked tile in its place, with the tab's name, a short preview of it (pictures or a
  few seconds of it moving) and "Unlock with Pro". The rest of the layout applies as usual.
- **Needs first:** signing and notarization, the first public release, author accounts and a server for listing, review and downloads, and
  Pro (see Free and Pro) before locked tiles. **Open:** whether add-ons can be sold,
  and the share for authors.

*Considered and not chosen:* tabs as native plugins loaded into the app. They would be faster, but macOS cannot limit what code loaded into
Underlay reaches, so they would get all of its permissions.

## Free and Pro

Decided 2026-12-15.

- **Launch: fully free.** Every tab and every feature of the first public release is free, with no account and no time limit.
- **Pro, later: a one-time purchase,** not a subscription. It is led by **new outfits for Clay** and includes **the agent** (see Clay,
  the assistant).
- **In the Clay game** (see Clay game: Mold), Pro also adds a shelf for winning sculptures, and clay colors and tools. The game's
  Supabase, once past its free tier, is the one running cost Pro's price helps pay for †.
- **Clay's four launch outfits stay free** (decided 2026-12-15): the spring coat and sprout, the summer hat, the fall coat and beanie, and
  the winter coat, scarf and beanie, each in its season, for everyone, before and after Pro exists. Nothing free at launch is taken away.
- **Pro adds new outfits later.** Which ones is **undecided**. Ideas to choose from †: holidays, weather (a raincoat on rainy days), the
  user's own colors.
- **Costs stay with the user:** the agent's harder steps use the user's own Claude key, so Pro pays for no server time; its price pays for
  the outfits, the agent's work on the Mac and the app.
- **Proposed †:** the purchase is checked on the Mac with a signed license file, which works offline; a small server only issues and restores
  licenses (see Scalability review). Locked Pro tiles in shared layouts (see the marketplace) show what Pro adds. A Pro outfit seen in a
  shared layout or the first-launch tour is shown, not hidden, with "Part of Pro".
- **Open:** the price; whether the Mac App Store is a second way to buy it (Apple's purchase there, a license file outside it).

## Scalability review (after the first few releases)

Asked for 2026-12-15. Plan only: a review, written up with what it finds and what to change, before the marketplace and Pro are built.
Scheduled after the first few public releases, so that it rests on real use and not on guesses.

**Code**

- **Adding tabs:** how much a new tab costs today (the panel interface, its settings, permissions, shortcuts, notifications, tests, the
  security check) and what a template or checklist would save. Whether `PanelHost` and the settings window grow with each tab or stay flat;
  start-up time and memory with every tab on, and with tabs that are off costing nothing.
- **Add-ons from other people:** whether the panel interface can be the one tabs by others use, in their own process, with the list of what
  they reach (see the marketplace). What must never be public: anything with Underlay's permissions. Versioning the interface so that an
  add-on keeps working across releases.
- **Linux and Windows without a rewrite:** what is shared already (`UnderlayCore` has no AppKit) and what is Mac-only (the window and modes,
  Messages, Calls, Controls, Spotify's scripting, Apple's on-device model). Options to weigh: Swift on Linux and Windows for the core with a
  native shell on each; or the core as a library behind a cross-platform shell. Which tabs make sense there at all. The goal is one core and
  thin shells, not a second app.

**Servers**

- **Update feed:** today Sparkle's appcast on GitHub Releases. Whether it holds with many users and several platforms, and staged rollouts.
- **Marketplace:** listing, review, signing and downloads; a CDN for the files; what happens to installed add-ons if the server is down (they
  keep working).
- **Pro licenses:** issuing and restoring only; checking stays on the Mac, so Underlay never needs the server to start.
- **Clay game:** Supabase (see Clay game: Mold): how close play comes to the free tier's limits (Realtime connections and messages, database
  size, Edge Function calls), how big the results and moves tables grow, when to move to the paid plan or to self-hosting, and whether a
  second region is needed.
- **Any Claude service:** none. Claude runs on each user's own key, sent from their Mac to Anthropic. The review confirms that nothing has
  crept in that routes Claude through a server of Underlay's.

**Costs**

- What each server costs per user per month at 1,000, 10,000 and 100,000 users, and which costs grow with use (downloads) or not (licenses).
- Claude costs nothing to Underlay, as it stays on each user's own key; the on-device model costs nothing to anyone. The review checks that
  this still holds, and what a user typically spends on their own key with Haiku 5.5 and Sonnet 5.5.
- Google's verification for the calendar sign-in, Apple's Developer ID and notarization as fixed yearly costs.

## Clay game: Mold (after launch)

Asked for 2026-12-15; the backend, the concept, the modes, friends, profile, results screens, 3D, scoring, ages, the shapes, the Clay
achievement and the 3D assets were decided later that day. Plan only; nothing is built. What the user decided comes first; what is
marked † is proposed and not yet approved.

**Decided**

- **A game with Clay, after the first public release.** Players play as Clay.
- **The concept: Mold.** Each round shows a target shape and the player pushes, pinches and stretches a lump of clay to match it. The
  score is how closely the clay matches the shape.
- **In 3D:** one lump of clay on a turntable that the player can spin. The background is **Clay's bedroom**, and objects from his room
  double as shapes.
  - **Spin:** drag on the background or the turntable's rim, two fingers turning on a trackpad, or ← and →. While a round runs, the board
    takes ← and → as a text field does, so they don't switch tabs.
  - **The shapes are things in his room:** the mug and the teapot on the desk, the rubber duck by the bath, the bell, the snowman and the
    star on the windowsill in winter, a donut on a plate. Later shapes come with new objects in the room, and seasonal ones with the
    decorations.
  - **"Clay himself"** is a small clay figure of Clay on a shelf; its target is a simple 3D model of his shape, made for Mold, not his
    2D rig.
- **3D assets:** the simple shapes (ball, cube, donut and the like) are **generated in code**; the bedroom, the harder shapes and Clay are
  **modeled in Blender by Chris himself.**
- **Scoring, the same in every mode, out of 100,** shown as the accuracy in percent:
  - **Shape match, 70 points:** how much of the target's volume the clay fills, minus the clay outside it.
  - **Outline match, 30 points:** how well the clay's silhouette matches the target's from the front, the side and the top.
  - **Time left breaks ties only;** it never adds to the score.
  - **70 and 30 are a starting value, not fixed.** After each round the player is asked **"Did this score feel right?"** with a thumbs up
    or down. **Every few weeks new weights are fitted from that feedback, offline,** and everyone switches to them together **at the start
    of a new season,** so that scores within a season stay comparable. **No live machine-learning model.**
- **The shape library:** the Daily picks its five from the library automatically, and new shapes are added in batches. **About 50 shapes
  before launch.** The first ones:
  - **Easy:** ball, cube, donut, mug, heart.
  - **Medium:** apple, mushroom, snowman, star, bell.
  - **Hard:** cat, rubber duck, teapot, Clay himself.
- **The Clay achievement:** a score over 90% on the Clay shape unlocks a **special Clay outfit**, and a **star on the Mold home page** goes
  from an empty outline to filled yellow.
- **Modes:**
  - **Daily:** released at midnight in each player's own time zone. Everyone gets the same five shapes for that date, 60 seconds per shape,
    and compares scores. The five are **two easy, two medium and one hard,** in that order.
    - The shapes belong to the date, not to the hour: someone in Tokyo and someone in New York sculpt the same five on the same date, hours
      apart.
    - **One scored attempt per account per date,** whatever the time zone, so changing the Mac's time zone can bring the shapes a few hours
      early but never gives a second try. Then practice on the same shapes, unscored.
  - **1v1:** two players sculpt the same shape side by side, best of five, 60 seconds per shape.
  - **Multiplayer:** 2 to 8 players sculpt the same shape, 60 seconds per shape, ranked after each round. **Five rounds;** each round's
    place earns points, **n for first place, n − 1 for second, down to 1 for last,** where n is the number of players; after the fifth the
    points decide the final places. Each player sees the others' lumps small, updated about once a second.
  - **Endless:** untimed practice, one shape after another.
  - **Scored modes (Daily, 1v1, Multiplayer) use the basic tools for everyone.** Pro's smoothing tool is available only in Endless.
- **No account for Daily and Endless.** They work on the Mac alone. A Daily played before signing in still counts if the player signs in
  on the same date.
- **Ages:**
  - **No minimum age to play Daily and Endless without an account.**
  - **Accounts and the online parts** (friends, 1v1, Multiplayer, leaderboards) need **13 and up in the US** and **16 and up in the EU and
    the UK, or the country's lower GDPR age where it differs.** It is checked with a **birthdate at sign-up.**
  - **The check:** at sign-up, the birthdate, and the country, filled in from the Mac's region and changeable. The age needed comes from a
    table in the app and on Supabase: 13 in the US; 16 in the EU unless the country set a lower age under GDPR (between 13 and 15 in
    several of them); 13 in the UK, whose UK GDPR age is 13, which "the lower age where it differs" gives.
  - **Only whether the player is old enough is kept, and the year of birth,** so that they can join when they are; not the full birthdate.
  - **Too young:** no account, a friendly note that Daily and Endless are there without one, and the Mac doesn't offer sign-up again for a
    day, so a second birthdate isn't simply tried at once.
  - **Players under 18 start on "friend code only"** for who can add them.
  - **Needs a legal check before launch,** which confirms the age table and covers the US children's privacy law (COPPA), GDPR's rule for
    children's consent and the UK's Children's Code, and whether online features need more for players from 13 to 17.
- **Friends:** added by username or friend code. A player sees which friends are online, invites them into a 1v1 or a multiplayer match,
  and has a daily leaderboard of friends only.
  - **Online** means the friend's Mold tab is open; otherwise their profile says when they last played.
  - **Invites last 2 minutes.**
- **Usernames:** unique, 3 to 20 letters, digits and underscores, chosen at the first sign-in and changeable once a month. A list of
  words that aren't allowed, and a report button on every profile. No real name. A friend code can be replaced, which stops the old one
  working.
- **Profile:** username, Clay in his outfit, wins, daily streak and best scores.
- **A Mold start page in Underlay, as its tab:** Daily, 1v1, Multiplayer, Endless, Friends, Leaderboard.
- **Game settings:** sound, match invites, notifications, and who can add you or see your scores.
- **Sign-in with Apple, Google or an emailed link, only for the online parts.**
- **Results screens:**
  - **Solo:** the FINISH banner, then the accuracy in percent.
  - **Multiplayer:** the FINISH banner, then everyone's accuracy in percent, then the points fly to each player and the standings reorder.
  - At the end of a match, the places are revealed from last to first, each with that player's Clay in his outfit beside their sculpture,
    the scores counting up, and the winner effects. Time left breaks ties.
  - **Original art only:** inspired by the finish screens of kart-racing games, with nothing copied.
  - **With Reduce Motion** the banner and the places appear at once, still, and the scores show their final numbers.
- **Leaderboards, and effects for winners.**
- **Pro outfits show on Clay in the game,** so other players see them. **Free players get basic Clay.** **Pro also puts winners'
  sculptures on a shelf and adds clay colors and tools.**
- **Not tied to Apple:** it must work on Windows and other systems later, so friends, leaderboards and matches don't rest on Game Center
  alone.
- **Backend: Supabase,** in place of a server of Chris's own: Postgres underneath, with Supabase Realtime for live matches. It starts on
  the free tier and can be self-hosted later, as Supabase is open source.
- **Not part of it:** remote screen sharing and any work-together feature.

**Proposed †**

- **Where it lives:** the Mold tab, off until turned on in Settings → Panels, so nobody who doesn't play sees it. The rest of Underlay works
  as before, with no account and offline.
- **The start page:** six large tiles, Daily, 1v1, Multiplayer, Endless, Friends and Leaderboard, with the player's Clay in his outfit at
  the top beside their username, streak and today's Daily state (to play, or the score). A gear opens the game settings, and the profile
  opens from Clay. Without an account, Daily and Endless are there and the online tiles say "Sign in to play online".
- **One game, more than one system:** the clay, the gestures and the scoring are written once, without AppKit, so that the Edge Functions
  and every client run the same code (as `UnderlayCore` does today). Each system draws the 3D scene its own way (Metal on the Mac),
  and Clay himself, outside the board, is drawn from his Rive rig, whose runtimes also exist for Windows and the web. A Windows or web
  client is then a thin shell, in line with "Linux and Windows without a rewrite" in the scalability review.
- **Accounts:** through Supabase Auth with Apple, Google or an emailed link; never Underlay's Google sign-in. Nothing from Underlay's tabs
  (calendar, messages, notes, clipboard) ever goes to Supabase. Deleting the account deletes the player's rows.
- **Profile:** shows Clay in his outfit and clay color, wins in 1v1 and Multiplayer, the current and longest daily streak, the best Daily
  total, the best score on a single shape, and the shelf for Pro players. What others see follows "who can see your scores".
- **Game settings** (the gear on the start page, also under Settings → Panels → Mold):
  - **Sound:** on or off, and how loud, for the game alone.
  - **Match invites:** from friends, or from nobody.
  - **Notifications:** a friend's invite, a friend passing your Daily score, a new Daily at midnight. They go through Underlay's notices,
    as a kind of their own in Settings → Notifications, so the bell and Mac alerts work as for the other tabs.
  - **Who can add you:** everyone, people with your friend code only, or nobody (under 18: "friend code only" at first, as decided).
  - **Who can see your scores:** everyone, friends, or only you. With "only you", your scores count for nobody else's leaderboard either.
  - **Show me online:** on or off; off, friends never see you online.
- **Game Center as an extra only:** on Apple systems it may add its achievements and invite friends from it, but every friend, score and
  match lives in Supabase, so Windows players are equal.
- **Clay's bedroom:** his bed, a desk, a window with the season outside, shelves. The board, a turntable with the lump, stands on his desk;
  Clay, in the player's outfit, sits beside it and reacts as the score rises. The round's target glows faintly in its place in the room,
  then appears as a see-through ghost on the turntable, the size the clay should reach.
- **3D assets in practice:**
  - Generated in code: the ball, cube, donut, heart and other shapes made of simple forms, from a few numbers each, so they need no modeling
    time and come out the same on every system.
  - From Blender: the bedroom, the harder shapes and Clay, modeled by Chris and exported as glTF (`.glb`).
  - Each target, whether generated or modeled, is turned into the scoring grid once, when it is added to the library, and that grid is
    what everyone is scored against; the model is only for drawing.
- **The round in 3D:**
  - The lump starts as a ball in the middle of the turntable, with the same amount of clay for every shape, set so that every target can
    be filled.
  - **Push** presses the surface in where it is dragged, **pinch** draws a point out of it (two fingers on a trackpad, or ⌥ and drag),
    **stretch** pulls a whole side longer (⇧ and drag). On Windows and with a mouse, the same with keys held; touch later.
  - Three small views in a corner show the clay's silhouette against the target's from the front, the side and the top, as the outline
    match counts them.
  - **60 seconds** per shape in every scored mode, with a "Done" to stop early; time left is kept with the score for ties.
  - **The clay is a grid of small cubes** (voxels, for example 64 on each side) computed in fixed steps with whole numbers, the same way on
    every system, so that a replay of the same gestures gives the same clay and the same score to the last digit. That lets an Edge
    Function check a result. It is drawn smooth over the grid, so it looks like clay, not cubes.
- **Scoring in detail:**
  - On the same grid: *inside* is the clay inside the target, *outside* the clay outside it. The shape part = (inside − outside) ÷ the
    target's volume, never below 0. Filling the target exactly gives 1; clay spilling over costs as much as clay missing.
  - The outline part: for the front, the side and the top, the overlap of the clay's and the target's silhouettes as a share of both
    together; the three averaged, 0 to 1.
  - The score = the shape weight × the shape part + the outline weight × the outline part, the weights adding up to 100 (70 and 30 at
    first), rounded to a whole number. A Daily's total is the five added, 0 to 500.
  - Each result keeps its two parts and the season's weights, so a score never changes after it is given, and new weights can be tried on
    every past round.
  - Nothing is moved or scaled for the player: the target stands on the turntable, so placing the clay is part of it.
- **Feedback and new weights:**
  - The question comes after each round, small under the accuracy, and can be skipped; one tap answers it. Only signed-in players' answers
    are sent, with the round's two parts, so nothing goes out from Daily or Endless without an account. Endless answers count too.
  - Every few weeks a script on Chris's Mac (not in the app or on Supabase) reads the answers and tries weights from 50/50 to 90/10, and
    picks the pair whose scores best tell thumbs up from thumbs down. A person looks at the result before it is used; if the gain is small,
    the weights stay.
  - **Seasons of about six weeks,** the same for the 1v1 rating, start at local midnight with the Daily. New weights are set for the next
    season ahead of time, and the start page says when scores were rescaled. Leaderboards and best scores are per season; the profile
    keeps each season's best.
- **The Clay achievement:**
  - Counts in every mode, Endless included: it rewards sculpting Clay well, not speed. "Over 90%" means 91 or more. A round in which
    Pro's smoothing was used doesn't count for it, so it can't be bought.
  - With an account it is checked like any result (the gestures replayed by an Edge Function) and kept with the profile; without one it is
    kept on the Mac and its gestures are sent for checking at sign-in, so it carries over.
  - The special outfit is earned, not bought: free players who earn it wear it too, and others see it in matches with "Earned in Mold".
    It is the one outfit that only this unlocks.
  - The star sits beside Clay at the top of the start page; when earned it fills yellow with a short sparkle (still with Reduce Motion),
    and its help text says how it was earned. Before that, its help text says "Score over 90% on Clay".
  - Under new weights a score can change meaning, but the achievement, once earned, stays.
- **Shape library:**
  - Shapes are data, not code: a name, a difficulty, the object's place in the bedroom, the model, and the scoring grid. New batches come
    from Supabase Storage, so they need no app update; the app keeps the shapes it has for offline play.
  - About 50 shapes before launch, roughly a third of each difficulty, and new batches of about ten after.
  - A new batch can be played in Endless at once, and can come in a Daily from the next season.
- **Daily:**
  - Each date's five are picked by `pg_cron` ahead of time so that no shape comes back within a week and the same five never repeat.
  - As time zones span about 26 hours, a date is open somewhere for up to about 50 hours, so its shapes reach clients a day ahead, sealed:
    a client opens them at local midnight. The Edge Function accepts a result for a date only while that date is open somewhere on Earth.
  - The client sends its gestures, not just a score, to an Edge Function, which replays them with the shared rules and writes the result
    only if it checks out. Clients can read results but never write them (row level security).
  - A daily streak, and a result card to share: the five scores and the five targets small, not the sculptures.
  - Playable offline once the date's shapes are on the Mac; the result is sent when it is online again, while the date is still open.
- **1v1:** quick match by rating, or a friend by invite. Each round both sculpt the same shape at the same time; the higher score takes the
  round (time left if equal), and the first to three wins. Each sees the other's lump small beside their own.
- **Multiplayer:** by quick match or a friend's room (the one who made it invites friends, and starts when they're ready).
- **Endless:** untimed, one shape after another from every shape in the room, unscored for leaderboards; a score is shown for each shape,
  and "Next" or "Again". The only mode with Pro's smoothing tool (see Pro in the game).
- **Live matches on Supabase Realtime:**
  - Each match is a Realtime channel: Broadcast carries each player's gestures to the others a few times a second rather than every frame,
    and Presence shows who is there and who dropped. Realtime only passes messages on, so it decides nothing: after each round an Edge
    Function replays every player's gestures with the shared rules and writes the scores, so a modified client can't win. Matchmaking is an
    Edge Function too.
  - Replaying a 3D round must fit in an Edge Function's time limits; the size of the grid is chosen with that measured, and in
    Multiplayer each player's round is checked in its own call.
  - A player who drops has a short time to come back; otherwise they lose the 1v1, or score 0 for the rounds they miss in Multiplayer.
  - A Supabase project lives in one region; players far from it have a slower connection. Mold stands that well: everyone sculpts at the
    same time, and nobody has to react to another's last move within a split second.
- **Friends:**
  - Who can add whom follows the game settings. Block and report from any name. No typed chat at first, only a few set reactions, so
    nothing needs moderating; chat can come later with moderation.
  - Online uses Realtime Presence while the Mold tab is open. Keeping it to the tab keeps Realtime connections for players who are
    playing (see the free tier).
  - Invites go to a 1v1 or a Multiplayer room, from the friends list or a friend's profile. With the Mold tab open, an invite comes at
    once; with it closed, Underlay looks for invites every 30 seconds or so with a plain request, which needs no Realtime connection, and
    shows one as a notice with Join and Decline.
- **Leaderboards:**
  - Daily, for each date: everyone and friends only, by total score with time left for ties. Friends only is shown first.
  - 1v1: a rating (Glicko-2), reset softly each season. Multiplayer: wins and average place per season.
  - Players whose scores are "only you" are left out of every board but their own.
- **Results screen, more:**
  - Solo is the Daily and Endless: after each shape, FINISH and its accuracy; after the Daily's fifth, also the total and the place among
    friends so far, and then among everyone.
  - 1v1 uses the Multiplayer screen, with a round won flying to the winner instead of points.
  - Multiplayer after each round: FINISH, then everyone's accuracy counting up beside their Clay and sculpture, then each player's points
    fly from their accuracy to their name in the standings, which slide into their new order. Equal points place higher with more time
    left in all; after the fifth round the final places follow, last to first.
  - The FINISH banner sweeps in with a short sound; each sculpture turns slowly beside its Clay.
  - Original art means: the banner, its lettering, the podium, the sounds and the motion are made for Mold. The finish screens of
    kart-racing games are the inspiration for how it feels (the banner, places revealed one by one, the count-up); no character, logo,
    font, sound, layout or other asset of any game is copied or imitated closely.
- **Outfits in the game:**
  - Basic Clay is Clay as he is now, with the four seasonal launch outfits, which stay free for everyone (see Free and Pro).
  - Each player wears one outfit; Supabase stores which one, and it goes to the other players in a match, on the results screen, on the
    profile and on leaderboards.
  - A Pro outfit is only accepted from a player whose Pro license an Edge Function has checked, so a free player can't show one by changing
    the client. Others see Pro outfits as they are, with "Part of Pro".
  - Outfits never change how the game plays: no advantage can be bought (see Pro in the game).
- **Winner effects:** for everyone who wins, free or Pro: Clay's victory pose beside the winning sculpture and an effect around him on the
  results screen, a mark beside the name on the leaderboard for the day's top Daily scores, and something small for streaks. In the colors
  of the season, like the decorations. With Reduce Motion they are still pictures.
- **Pro in the game:**
  - **The shelf:** a Pro player's winning sculptures (1v1 and Multiplayer matches won, and each date's best Daily shape) stand on a shelf in
    Clay's bedroom, on their profile, which friends can visit. A sculpture is kept as its grid, packed to a few kilobytes, so no pictures are
    stored. A free player sees the shelf as a locked tile with "Part of Pro", as Pro tabs are in shared layouts.
  - **Clay colors:** the lump in colors other than the basic one, in every mode. Others see them in a match, on the results screen and on
    the shelf. A color never changes the score.
  - **Tools:** smoothing first, available only in Endless. More may follow (a stamp for texture, a knife for a clean edge), under the same
    rule: scored modes use the basic tools for everyone, so no advantage can be bought.
- **Supabase:**
  - **Tables** in its Postgres, roughly: players (beside Supabase Auth's own users) with username, friend code, settings, year of birth and
    whether they are old enough; friendships, requests and blocks; invites; shapes; seasons and their weights; daily dates and their five
    shapes; daily results; matches with their players, rounds and gestures; each result's two parts; score feedback; ratings; outfits and
    clay colors worn, and achievements; shelf sculptures; licenses checked; reports.
    Every table has row level security: a player reads what is theirs, their friends' and the leaderboards, as far as each player's
    settings allow, and writes only their profile, settings, friend requests and invites.
  - **Edge Functions** for what must be trusted: the age check at sign-up, checking a Daily result or a round, matchmaking and rooms,
    ratings, checking a Pro license.
  - **Leaderboards** are SQL queries on indexed results, with the busiest kept in a view that `pg_cron` refreshes every minute. `pg_cron`
    also picks each date's shapes ahead of time.
  - **Keys:** the app carries only the public (anon) key, which row level security limits. The service-role key stays in Supabase's
    settings and the Edge Functions, never in the app or its repository; `scripts/security-check.sh` is to look for it, as it looks for
    `sk-ant-` keys.
  - **The free tier** (checked 2026-12-15): 500 MB of database, 200 Realtime connections at once, 2 million Realtime messages a month,
    50,000 monthly active users, 500,000 Edge Function calls a month. A free project pauses after a week without use, which matters only
    before launch. The paid plan comes when play nears these.
    - Connections: one per player with the Mold tab open, so about 200 players in the tab at once, or 25 full Multiplayer rooms.
    - Messages are likely to run out first, and Multiplayer most of all: every gesture goes to up to seven others. A 1v1 of five rounds,
      with gestures sent about twice a second, is roughly a thousand messages; a full Multiplayer match is several times that, more if
      each delivery counts as a message (to be checked with Supabase). So the free tier holds on the order of a thousand or two matches a
      month. To be measured in the first tests; looking for invites by plain request and showing others' lumps once a second already help.
  - **Backups:** the free tier has none, so a nightly export with the Supabase CLI is copied somewhere else, and a restore is tried before
    launch. The paid plan adds daily backups.
  - **Self-hosting later:** only features that self-hosted Supabase also has are used, so a move is the database dump, the Auth users and
    the Edge Functions onto a machine of Chris's own, and a new address in the app.
  - Pro licenses (see Free and Pro) can be issued and restored by an Edge Function in the same project, or stay apart so the game never
    touches them.
- **Privacy:** the game settings say what Supabase keeps (username, year of birth and whether old enough, friend list, scores, matches,
  outfit and clay color, achievements, shelf sculptures, answers to "Did this score feel right?", the time zone's offset for the Daily)
  and that nothing else from Underlay goes there. Daily and
  Endless without an account send nothing at all.

**Open**

- How the special Clay outfit looks.
- How the 3D clay is drawn on each system, and the grid's size, once a replay's time in an Edge Function is measured.
- The Supabase region. How the Edge Functions (TypeScript on Deno) run the shared rules: the Swift rules compiled to WebAssembly, or the
  rules written a second time in TypeScript with tests that both give the same results.
- Whether chat comes later.
- Whether the game is free for everyone with Pro (outfits, the shelf, clay colors and tools) as the only paid part (as proposed); which
  Pro outfits, colors and tools come first (outfits are still undecided under Free and Pro).
- Windows, web or phone first after the Mac.

**Built so far (2026-12-15):** the first offline part, as the Mold tab, on by default and last in the tab order. The shared rules in
`UnderlayCore/Mold`: a 48³ grid (the spec's 64 can follow once a replay is timed), push, pinch and stretch as whole-number strokes, the
ten easy and medium shapes made in code, the 70/30 score, a smooth mesh, and the Daily's five shapes from the date alone (2 easy, 2
medium, and a medium in the hard place until there are hard shapes). The Daily (60 s a shape, played once, a shape left when Underlay
quits counts 0, the day's total out of 500, the streak) and Endless (any shape, best score kept) in `mold.json`. The clay on a SceneKit
turntable with the target see-through over it, in a stand-in bedroom of plain boxes; the start page's six tiles, the four online ones
locked; Clay's star as an outline; the FINISH screen with the accuracy counting up (still with Reduce Motion). Decided while building:
the clay starts as a squat lump holding as much as the target, not a ball, which would match the ball untouched; the tools change the
clay's amount a little rather than keeping it exactly; with ten shapes, the same five can come again on another day, but never the same
easy ones two days running. Not yet: the thumbs-up question (it needs an account), Clay's own picture on the start page in a build
without the app's resources, and everything that needs Supabase.

**Needs first:** the first public release, Clay's rig working in the app, Pro and its licenses (for Pro outfits, the shelf, colors and
tools in the game), about 50 shapes with their models and the bedroom, and the legal check of the ages.

## Approaches considered

1. **One app, each panel a separate module behind a small panel interface** *(recommended)*. One install and one
   settings window; a panel that fails can be turned off alone.
2. **A window manager that places the real Terminal, Messages and VS Code windows.** Far less to build, and all of
   Messages would work, but macOS does not let an app embed another app's window, so it would not be one panel.
3. **Everything in web views.** Simple for VS Code and Claude; impossible for Messages and poor for the terminal.

## Build order

Each part gets its own task plan when it starts, and works on its own when it ends.

1. **Window and modes:** names, background layer with click-through, slider from 10%, lock, on-screen snapping, reset,
   sign-in window.
   Then **Google Tasks** in the calendar.
2. **Panels and settings:** panel switching, the settings window, custom shortcuts, appearance.
3. **Apps, Notes, Calculator, Terminal, VS Code, Claude and Spotify, in parallel,** each by its own agent in its own git worktree, then merged
   and tested together. Claude starts once Terminal's terminal view exists.
4. **Notifications** for the panels that exist by then: Calendar and Tasks, Terminal, Claude, Spotify.
5. **Journal and Photos, in parallel,** each by its own agent in its own git worktree, starting right after the merge and
   alongside the notifications. What they need from the shared panel interface is already there.
6. **Seasonal decorations.** Right after the notifications, because their bell goes into the same row as the tabs. Small, and
   needs no trial.
7. **Clipboard.** Right after the decorations and before Messages: it needs no trial beyond a short check of macOS's
   clipboard permission, and no other panel.
8. **Messages:** trial first, then reading and sending, then whatever the trial proved, and its notifications.
9. **Calls,** with missed-call notifications. Right after Messages, because it shares Full Disk Access, the read-only
   database reading and the names from Contacts. A short trial first: reading the list, and what macOS asks before dialing.
10. **Updates and release:** Sparkle, GitHub release, setup guide. Photos, Contacts and clipboard access can also be lost with an
   unsigned update, like the other permissions.
11. **Clay, the assistant,** once his rig works in the app. Underlay's actions as tools first, then the card, then the circle and Clay in Front.
12. **First launch with Clay,** together with the landing page and before the first public release, after the assistant so the tour can end on it.
13. **Add-on marketplace,** after the first public release: themes and layouts first, as they are data only; tabs by others last, once review
    is in place. Locked Pro tiles come with Pro.
14. **Scalability review,** after the first few releases and before the marketplace and Pro are built.
15. **Pro,** a one-time purchase: new outfits for Clay (the four launch outfits stay free) and the agent (11), with a license server that
    only issues and restores.
16. **Clay game, Mold,** after Pro, so Pro outfits can show in it: the 3D clay, its gestures and the score as shared code that gives the
    same result on every system, with Clay's bedroom, the shapes made in code and then the modeled ones, and Endless and the Daily offline
    first, as they need no account; then Supabase with accounts and the age check (after the legal check), the profile, the game
    settings, the Daily leaderboards and the score feedback; then friends and invites; then 1v1, then Multiplayer, with the results
    screens; then the Clay achievement, outfits, clay colors, smoothing, the shelf and winner effects; then a client for Windows.
