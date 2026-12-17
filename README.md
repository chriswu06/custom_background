# Underlay

A Mac menu bar app that puts your Google Calendar week on the desktop, behind your icons and windows. One shortcut brings
it to the front, with more panels beside it.

**Contents:** [Three modes](#three-modes) · [Panels](#panels) · [How to use each](#how-to-use-each-panel) · [Shortcuts](#every-shortcut) · [Settings](#every-setting) · [Permissions](#every-permission) · [Google](#connecting-google) · [Your data](#your-data)

**Still being built.** There is no download yet, and the app isn't signed by Apple. The [setup guide](docs/setup-guide.md) is ready for
the first one. Planned parts are in [the design](docs/superpowers/specs/2026-12-12-underlay-additions-design.md).

## Build and start

Needs macOS 14 or later and Xcode 26 (Swift 6.2).

```
scripts/build-app.sh
open build/Underlay.app
```

Run the tests with `swift test`. To look around without any account, use `swift run Underlay --demo`. If the first of these waits
without end, SwiftPM is asking the Keychain for a password it doesn't need: add `--disable-keychain`.

After the app icon changes, Mac alerts can keep showing the one before, even after a new build and `killall Dock NotificationCenter usernoted`:
macOS keeps the icon it drew in its own cache, which those don't clear. Restarting the Mac clears it.

## Three modes

⌥⌘K goes from one to the next. The menu bar icon has them too.

| Mode | What you see |
|---|---|
| Invisible | Nothing |
| Translucent | The calendar just above the wallpaper, or the last tab if it is a calm one, such as Notes, Habits or Maps (Settings → Appearance → Background shows). Clicks go through it. |
| Front | The last panel you used, above all windows. This is where you edit, move and resize. |

**Front on half the screen:** Settings → Appearance → Front, or Front in the menu bar menu, puts Front on the left or right half of its screen. Another app, such as VS Code, can then
have the other half with macOS tiling: drag its window to that edge of the screen, or choose Window → Move & Resize in it. Front stays on its half while you work in the other app; Translucent keeps its own place. ⌥⌘\ switches Front between the whole screen and
the half chosen last (the left one until you choose), from any app, and brings it up with the keyboard if it wasn't shown. ⌥⌘L, the first idea,
is Downloads in Finder and Safari; neither macOS, VS Code nor Underlay has a use for ⌥⌘\.

In Front, ← and → switch panels while you aren't typing (a web page such as the map keeps them only while a field in it is in use); ⌃⌥← and ⌃⌥→ always do. To write in a panel, click it or just start typing. All of these can be changed in Settings →
Shortcuts. Settings → Panels turns panels on and off and sorts them. Tabs that have no room in a narrow window are in the … menu at the end of the icons.

**Switching tabs from any app:** hold ⌥⇥ for a wheel in the middle of the screen, point at a tab (or anywhere in its direction, beside the wheel), and let go. Or tap ⌥⇥, then click a tab or press 1 to 8. ⌥⇥
twice, or ⇧⌥⇥, lists every tab and filters while you type. The wheel has the 8 tabs you use most, chosen once a day; right-click a tab's icon, or use
Settings → Panels → Tab Wheel, to pin, swap or remove them.

**Slide-out panel:** ⌥⌘U slides Underlay in from the right edge of the screen, over any app, also one in full screen, about a third of the screen wide. It shows
the tab you used there last (Claude the first time), with every tab's icon at the top in your usual order, and the tab wheel, the bell and Settings as in Front. The shortcuts
of Front work there too: ← → and ⌃⌥← ⌃⌥→ switch tabs, Return and typing start typing, and the tab wheel and the search open their tab in the panel. ⌥⌘U again, or a click in another app, slides it away, and so does Esc in a tab
that has no use for it; Translucent or Invisible is then as it was. The pin at the end of the row keeps it open while you click and work in another app, such as VS Code, until you
unpin it or press ⌥⌘U; it stays pinned for the next time. VS Code has no shortcut of its own on ⌥⌘U. In Front, ⌥⌘U leaves Front; with Front on half the screen, it gives Underlay's
half the keyboard.

**Quick capture:** ⌃⌥N opens a small window over any app for a note or a Google task. ⇥ changes between the two, Return saves, ⇧Return starts a new
line. Esc closes it and keeps the text for the next time. For a task, the first line is the title.

In Front, the glass glows in the colors of the season. Scenes of the season rest on the panel icons and stand along the bottom edge of the window, and a few small things lie on its top edge: heaps of snow, blossoms, drops of dew or leaves. They never cover anything or take a click.
Settings → Appearance changes or removes them.

## Panels

| Panel | What it does | What it needs |
|---|---|---|
| Calendar | Google Calendar and Google Tasks, with editing. Events with a place can show when to leave, with a click to the route | Your own Google client file, see below. For when to leave, an address in Settings → Panels → Calendar |
| Apps | Opens the apps on this Mac | – |
| Notes | General notes, and coding notes tied to a line in a project ([file format](docs/notes-format.md)) | VS Code, to open a note's line |
| Journal | One entry per day, beside that day's calendar | – |
| Messages | Reads your conversations, sends texts, pictures and files, reacts with any emoji, replies in a thread and edits through the Messages app. Attach with the paperclip, by dropping or by pasting; react or reply with the smiley or a right-click on a text | Full Disk Access; Contacts, for names; control of Messages, asked for with the first text you send; and Accessibility for reactions, replies and edits |
| Calls | Recent and missed calls, and starting one through Phone or FaceTime, whose window is hidden once the call is placed. When a call comes in, Underlay's own alert and a card in Front show who it is with Answer and Decline, and Mute and End during a phone call; they press the buttons of macOS's own call alert. Answering opens the Calls tab, with a FaceTime call's picture in it | Full Disk Access and Contacts, as for Messages. For phone calls, your iPhone with "Calls on Other Devices" turned on. For answering from Front, Accessibility and FaceTime's alerts |
| Gmail | Gmail's own web page, with the number of unread mails on the tab | Your Google account, signed in there |
| Slack | Slack's own web page, with a badge on the tab | Your Slack workspace, signed in there |
| Drive | Google Drive's own web page with your recent Docs, Sheets, Slides and other files, which open in the tab | Your Google account, signed in there. Gmail and Drive share the sign-in |
| Maps | Waze's own web page, with the traffic and the way to a place | Your location if you want it, which macOS asks about once |
| Browser | Web pages in tabs, with back, forward and an address field, which also searches | Nothing |
| Habits | A few daily things to tick, with the days before, streaks, and a whole year of each behind its arrow | – |
| Screen Time | How long each app was in front today | Choose "Start"; until then nothing is counted |
| Clipboard | What you copied, to copy again or delete | Choose "Start"; until then nothing is recorded |
| GitHub | Pull requests that wait for your review, your own with their checks, the latest builds and your issues. Its second part is the whole GitHub website | For the overview, GitHub's command line tool: `brew install gh`, then `gh auth login`. For the website, signing in there |
| Files | Pinned and recent files and folders, and a search by name. Drop something on it to pin it | Spotlight, which is on unless you turned it off |
| Weather | Now, the next 24 hours and seven days, from [Open-Meteo](https://open-meteo.com) | Your location, or a city which you look up in the tab |
| Clock | The time and date, large, and the cities you add (＋, or Return), each with its time, how far ahead it is and whether it is day there. Right-click a city to remove it. Stays in Translucent | – |
| News | Headlines by topic, each mixed from several sources, and from single sources, looked up every four hours; a click opens the story in the tab. Hidden during the work rounds of Focus | The topics and sources, which you choose in the tab |
| Focus | A timer with rounds of work and breaks. During a round, badges and alerts are held back; its end says how many there were | – |
| Photos | The Photos library on this Mac, only to look at | Choose "Show My Photos…" and allow access |
| Calculator | Calculations, graphs, variables with sliders | – |
| Terminal | Your shell in tabs: ⌘T new, ⌘W close, ⌘+ ⌘− ⌘0 text size. `code .` opens the folder in the VS Code panel, `code --vscode .` in VS Code itself | – |
| VS Code | The real editor, through VS Code's own local server | VS Code. The first time, you accept Microsoft's terms for the server, which VS Code then downloads. |
| Claude | Chat, and the list of your Claude Code sessions. "Duet" shows Claude Duet's own web page | [Claude Code](https://code.claude.com) 2.1.259 or later, signed in. For Duet, your Claude account, signed in there |
| Spotify | Plays and browses Spotify, with lyrics from [LRCLIB](https://lrclib.net) | The Spotify app for playback; for the rest, your own Client ID (Settings → Panels → Spotify lists the steps) and Premium |
| Mold | Clay's game: sculpt a lump of clay on a turntable until it matches a see-through shape, scored on how closely it does. The Daily is five shapes a day, easy to hard, a minute each, played once; Endless has no timer. Offline for now: 1v1, Multiplayer, friends and leaderboards come with accounts | – |
| Controls | Wi-Fi, Bluetooth, dark mode, Night Shift, keeping the display awake, brightness, volume, sound devices, display size, the batteries of this Mac, AirPods and Magic accessories, the disk, the Dock, hot corners, Finder, screenshots, key repeat and the trackpad, changed right there; links to the pages only System Settings may change, such as Privacy & Security, FileVault and Focus. A tab that needs the internet offers Wi-Fi and this tab while the Mac is offline | Bluetooth, and control of System Events for dark mode and the Dock: macOS asks the first time |

## How to use each panel

A right-click on a panel's icon pins it to the tab wheel, swaps it there or removes it. In most lists a right-click shows what else you can do.

**Calendar.** ‹ Today › moves by a week. Click an empty time, or +, for a new event or task. Click an event for its details: guests, your answer, the Meet link, Edit and Delete. Drag
an event to move it, also to another day, or its bottom edge to change its end; both go in steps of 15 minutes. Events that repeat or have guests ask first which ones you
mean and whether to send updates. Which calendars and task lists are shown is in Settings → Account.

**When to leave.** After you choose an address in Settings → Panels → Calendar, events of the next 24 hours that have a place say "Leave by". A click opens the route: a drive in the
Maps panel, a walk or public transit in Apple Maps.

**Apps.** Type to search, Return opens. A right-click shows the app in Finder.

**Notes.** General notes and Coding notes are the two parts of the switch. ⌘N starts one, ⌘↩ adds or saves it, the circle completes it. A coding note belongs to a line in a file, and a click
opens that line in VS Code. Project folders are added in Settings → Panels → Notes.

**Journal.** One page per day. ‹ Today › moves by a day, and the date opens a month to choose from. It saves by itself. ⌘F searches the page.

**Messages.** ↑ and ↓ go through the conversations. Return sends, ⇧Return starts a new line. The paperclip, dropping or pasting attaches files. A right-click on a text, or the smiley beside it,
reacts to it, replies to it or edits it. Besides the six reactions, + (or Other Emoji… in the right-click menu) has every emoji, by group or searched by name, in the skin tone
chosen with the hand; those you used last come first and next to the six. Reply puts what you answer above the field; the next text you send goes into that thread, and × makes it a text of its own
again. A reply is only text. For a reply, and for an emoji Messages doesn't list among those used lately, Messages comes to the front for a moment, as for an edit. The bell beside a conversation's name, or a right-click on it in the list, hides or shows its alerts. That
happens in Messages itself, so it also holds on your iPhone, and Underlay then gives no alert for it either. New conversations, and marking texts as read, are done in the Messages app, which the button at the top opens.

**Calls.** The list shows recent calls, "Missed" only those. The three buttons of a row call by phone, FaceTime audio or FaceTime video. To call someone new, type a name or a number in the field. While a call you started or answered here goes on, it fills the tab: who it is, how long it has gone on, and round buttons for Mute,
FaceTime's picture (Video Here), FaceTime or Phone itself, and End. The sound and the camera are still FaceTime's or Phone's: macOS lets no other app carry a phone or FaceTime
call, so these buttons press the ones in their window, and those it doesn't offer at that moment are gray. With Video Here, the other person's picture comes from FaceTime's window,
whole, with FaceTime's own buttons and name bar covered, and your own picture from the camera, which Underlay shows and keeps nowhere. While it is shown, FaceTime's window is made as large as the tab, so the picture is sharp, and gets its size back after the call. End always works: when FaceTime has hidden its End button, Underlay closes the call's window, and if the call still goes on, it brings FaceTime to the front to end it there. When the call ends, the tab is back to the list in about a second and a half.

**Gmail, Slack, Drive, Maps.** These are the services' own pages, and you sign in there. Links to other places open in your browser. The compass button opens the page itself in your browser.
Windows that a page opens, such as a sign-in or a message, lie over the page inside the tab, with Close at the top; Back closes them too. Adding or switching a Google account in Gmail or Drive ends in the tab itself.
Settings → Panels signs out and deletes their data. Maps is Waze.

**Browser.** ⌘L goes to the address field, which also searches, with Brave Search unless you choose Google or DuckDuckGo in Settings. To see two pages side by side, right-click a tab and choose Show Beside Current Tab, or click the split button beside + for a new page on the right. The side you last clicked is the one the address field acts on; drag the line between them to resize.

**GitHub.** "Overview" lists reviews, your pull requests, builds and issues. "GitHub" is the whole website, with its own sign-in. A click in the overview opens the page there.

**Files.** Type to search by name, Return opens. Drop a file or folder to pin it. A right-click unpins, shows it in Finder, copies its path, or opens a folder in VS Code.

**Weather.** "Use My Location", or look up a city. The pin at the top changes the place.

**News.** "Topics & Sources" is where you choose, up to twelve together. A topic mixes several sources. You can add any site that has a news feed by its address. "More", or a name at the top, shows all of one topic or
source. A story opens in the tab; "‹ Headlines", ⌘[ or Esc goes back.

**Focus.** Choose how long a round is and press the round button, or Space. Skip goes on to the break or the next round, End starts over. The bars show the rounds until the long break. Badges and alerts
are held back during a round.

**Habits.** Tick the circle, or press 1 to 8. The squares are the days before; click one you forgot. The arrow at the end of a row shows a whole year, with the longest streak.

**Mold.** Its cube is beside the bell and Settings, not in the row of tabs, and ← → pass it by. Drag the clay to push it in, with ⌥ to pinch a point out, with ⇧ to stretch a side, or choose the tool with 1 to 3. Drag beside the clay, scroll sideways or press ← → to spin the turntable; T shows or hides the target. Return or Done scores the clay. A Daily shape left when Underlay quits counts 0.

**Screen Time.** "Start" begins the counting, "Stop…" ends it and deletes what was counted.

**Photos.** Return opens the chosen photo, ← and → go on, Space plays a video or Live Photo, Esc goes back. ⌘C copies.

**Clipboard.** Double-click something, or choose it and press Return, to copy it again. ⇧↑ and ⇧↓ choose several, ⌫ deletes them. The buttons at the top pause and clear.

**Calculator.** Just start typing. `y = x^2 - 3` draws a graph, and a letter such as `a = 1` becomes a slider. In the graph, scroll with ⌥ for x only or ⇧ for y only.

**Terminal.** Your own shell. `code .` opens the folder in the VS Code panel, `code --vscode .` in the app.

**VS Code.** Starts after you agree to Microsoft's terms. Its extensions and settings are its own, apart from the VS Code app's.

**Claude.** "Chat" answers without tools, so it can't see your files. "Sessions" lists your Claude Code sessions and starts new ones in a folder. "Duet" is Claude Duet's web page.

**Spotify.** In a wide window, Recently Played is at the left of the player (click a song to play it again) and Up Next at the right. Turn the wheel with the pointer or ↑ and ↓. Return chooses, Esc goes back, Space plays and pauses. Typing searches. While a song is shown, ↑ and ↓ change the volume.

## Every shortcut

In every app (Settings → Shortcuts changes them):

| Keys | What they do |
|---|---|
| ⌥⌘K | Next mode: Invisible, Translucent, Front |
| ⌥⇥ held | Tab wheel: point at a tab and let go |
| ⌥⇥ tapped | The wheel stays: click a tab, or press 1 to 8 |
| ⌥⇥ twice, or ⇧⌥⇥ | Search all tabs: type, ↑ ↓, Return |
| ⌃⌥N | Quick capture: ⇥ changes between note and task, Return saves, Esc closes and keeps the text |
| ⌥⌘\ | Front on the whole screen or the half chosen in Settings → Appearance; from any app, and it brings Front up with the keyboard |
| ⌥⌘U | Slide-out panel from the right edge; again to slide it away. In Front it leaves Front; with Front on half the screen it gives that half the keyboard |

In Front (Settings → Shortcuts changes the first two):

| Keys | What they do |
|---|---|
| ← → | Panel before or after, while you aren't typing. In Photos they go through the photos while one is open |
| ⌃⌥← ⌃⌥→ | The same, also while typing |
| Return | Starts typing in the panel |
| Esc | Stops typing, or goes back |

In a panel:

| Panel | Keys |
|---|---|
| Editors of events and tasks | ⌘S saves, Esc cancels |
| Notes | ⌘N new, ⌘↩ adds or saves |
| Journal | ⌘F finds, ⌘G next, ⇧⌘G the one before |
| Apps, Files | Letters search, ↑ ↓, Return opens |
| Messages | ↑ ↓ conversations, Return sends, ⇧Return new line |
| Browser | ⌘L address, ⌘T new tab, ⌘W close tab (or the active side of two), ⌘⇧T reopen it, ⌘1–⌘9 and ⌃Tab choose a tab (two side by side count as one) |
| News | ⌘[ or Esc back to the headlines |
| Focus | Space starts and pauses |
| Habits | 1 to 8 tick a habit for today |
| Mold | 1 to 3 tool, ← → spin, T target, Return done or next |
| Photos | Return opens, ← → , Space plays, Esc back, ⌘C copies, ⌘+ ⌘− ⌘0 size |
| Clipboard | ↑ ↓, with ⇧ for several, ⌘A all, Return or ⌘C copies, ⌫ deletes |
| Calculator | ⌘Z brings back a deleted line |
| Terminal | ⌘T new tab, ⌘W closes it, ⇧⌘[ ⇧⌘] tab before and after, ⌘1 to ⌘9 that tab, ⌘K clears, ⌘+ ⌘− ⌘0 text size |
| Claude chat | Return sends, ⇧Return new line |
| Spotify | ↑ ↓, Return, Esc, Space, letters search |

## Every setting

The gear next to the bell, or Settings… in the menu bar menu.

| Page | What is there |
|---|---|
| General | Show in Dock (off: like a menu bar app, Underlay has no Dock icon and no dot; turned on, a click on the icon brings back Translucent), launch at login, the version, Check for Updates… |
| Appearance | Front on the whole screen or on its left or right half (also in the menu bar: Front); light or dark, or Match wallpaper, which follows the wallpaper behind the window and takes its colors (also in the menu bar: Light or Dark); what Translucent shows (the calendar, or the last calm tab) and how solid it is; seasonal decorations by date, one season, or off; the clock; the first day of the week |
| Account | Google sign-in, the calendars and task lists that are shown |
| Panels | Which panels there are and in which order, the tab wheel, and the settings of each: |
| – Calendar | Your address and how you travel, for "Leave by" |
| – Notes | Project folders with coding notes |
| – Journal | Shows its folder in Finder |
| – Calls | FaceTime video in the tab |
| – Gmail, Slack, Drive, Maps, GitHub | Sign out and delete the data. Gmail and Slack can count what is unread from the start |
| – Browser | Which site searches; delete cookies and data |
| – Focus | Lengths of rounds and breaks, after how many rounds the long break comes, and what starts by itself |
| – Clipboard | Recording, how much is kept, Clear All… |
| – Calculator | Angles and decimals |
| – Terminal | Text size, Option as Meta, how far you can scroll back |
| – VS Code | The folder at the start; forget the agreement and all data |
| – Spotify | Your Client ID, sign-in, lyrics |
| Notifications | For each kind: listed under the bell, shown as a Mac alert; how early events remind you |
| Shortcuts | The shortcuts in the first two tables above |
| Permissions | What macOS allows Underlay, with a button to each place in System Settings |

The menu bar menu also has Open Calendar, Tab Wheel, Quick Capture, Slide-Out Panel, the three modes, Front on the whole screen or a half, with Whole or Half Screen (⌥⌘\), Reset Position, which brings the window back to its first place, and Refresh.

## Every permission

None is needed to start. Each is asked for when you use what needs it. Settings → Permissions shows which are on, except for control of Messages and notifications, which are only in System Settings.

| Permission | What it is for | Without it |
|---|---|---|
| Full Disk Access | Reading Messages and the call history | Those two panels stay empty; calling still works |
| Contacts | Names in Messages and Calls | Numbers and addresses instead of names |
| Control of Messages | Sending texts and files | You can only read |
| Accessibility | Reacting to, replying to and editing texts; muting, hanging up and FaceTime's picture in the Calls panel | Those don't work |
| Screen Recording | FaceTime's picture in the Calls tab, which is off at first | The video stays in FaceTime |
| Camera | Your own picture in the Calls tab during a video call, asked the first time you click Video Here | A gray tile in its place |
| Location | Weather where you are, and your place in Maps. Waze asks for it by name | You look up a city |
| Photos | The Photos panel | It stays empty |
| Notifications | Mac alerts | Notices are only under the bell |
| Pasting from other apps | The Clipboard panel's history, if macOS asks for it | Nothing is recorded |

What you run in the Terminal, Claude and VS Code panels doesn't get these permissions. macOS asks for those programs by their own name.

## Notifications

The bell beside the panel icons lists what Underlay noticed: events that start soon, tasks due today, new texts, missed calls, long commands that
ended in the Terminal panel, and Claude Code sessions that are done or need you. Song changes can be added. Each kind can also
show a Mac alert; Settings → Notifications has the switches. The gear next to the bell opens Settings. If you turn off the alerts of Calendar, Messages or Phone themselves in favor of these, let
Underlay launch at login, as it only announces things while it runs.

## Connecting Google

1. In the [Google Cloud Console](https://console.cloud.google.com), make a project, and turn on the **Google Calendar API** and the
   **Google Tasks API**.
2. Under Google Auth Platform, add yourself as a test user. Under Clients, create one of the type **Desktop app** and download its
   JSON file.
3. In Underlay's menu, choose **Sign In…**, select that file and continue in the browser.

If you signed in before Underlay had tasks, see [Turning on Google Tasks](docs/google-tasks-setup.md).

## Your data

- For the tab wheel Underlay counts how often you use each tab: two numbers per tab, only on this Mac.
- Underlay has no server. It talks to Google, Spotify, LRCLIB, Open-Meteo and the news sources you choose directly, and only for the panels you use. Open-Meteo
  gets the city you look up or, if you allow it, where your Mac is to about a kilometer; Apple then looks up the name of that place. Waze gets your location only if you allow it. The GitHub panel asks GitHub through its own tool, whose sign-in Underlay doesn't see. It asks GitHub for a newer
  version only when you click Check for Updates….
- When to leave for an event is off until you choose an address in Settings. Then Apple Maps gets that address and the places of your events in the next
  24 hours. When you click a note, Waze gets both addresses for a drive, and Apple Maps for a walk or public transit.
- Sign-ins are kept in the macOS Keychain. Settings and notes are on this Mac; coding notes are in their project's folder.
- Habits are in `~/Library/Application Support/Underlay/habits.json`, and Mold's Daily results and best scores in `mold.json` beside it.
- Spotify tells Underlay what is playing, what plays next and what you played lately, which is all the panel shows. Underlay keeps none of it.
  A song's Mac alert shows its cover, which Underlay fetches from Spotify's servers as the panel does, and only if you let it ask the Spotify app.
- Match wallpaper looks at a small copy of your wallpaper on this Mac and keeps nothing. The Clock keeps only the names of the time zones you add.
- Screen Time counts only after you choose "Start", and only while Underlay runs. It keeps the apps and their times of today and yesterday in
  `~/Library/Application Support/Underlay/screen-time.json`; "Stop…" deletes them.
- Journal entries are text files in `~/Library/Application Support/Underlay/Journal`, one per day. Underlay sends them nowhere.
- The Clipboard panel keeps its history in `~/Library/Application Support/Underlay/Clipboard`, not encrypted, readable by your user account
  only and left out of Time Machine. What password managers mark as private is never read; a password from an app that doesn't mark it
  is kept like any other text. Pause and Clear All are in the panel.
- The Messages panel reads what the Messages app keeps on this Mac. It keeps no copy of your texts, and a text you read in
  Underlay stays unread in Messages. A picture or file you send is first copied to `~/Library/Messages/Attachments/Underlay`, because Messages
  can't read it elsewhere; the copy stays there, as Messages shows it in the conversation. Names from your contacts are only held in memory.
- The Calls panel reads the call history of this Mac in the same way. Underlay doesn't make, hear or record calls itself. For the state of a
  call you started, it looks at whether FaceTime or Phone uses the sound, not at what is said. If you turn on video in
  the tab, it shows the picture of FaceTime's window and no other, and your own camera's picture, and keeps nothing.
- The Photos panel only looks at your library. Originals kept in iCloud are downloaded by macOS when you open, copy or drag one.
- The Claude and VS Code panels run the tools you installed, which follow their own privacy rules.
- The Browser keeps no history. While "Keep tabs when Underlay quits" is on, it saves the address and title of each open tab in its settings
  on this Mac, to open them again; turning it off, or Delete Cookies and Data, forgets them.
- The Controls tab changes this Mac's own settings only when you click, and sends nothing anywhere. Its Bluetooth, brightness and Night Shift
  switches use macOS's private parts, as Control Center does, so a macOS update could stop them. Each change is read back: one that didn't
  happen turns the switch into a link to System Settings, and the brightness slider into the brightness keys' steps, until the next macOS
  update, when Underlay tries again. The batteries of AirPods and Magic accessories come from `system_profiler`, read on this Mac every half
  minute while the tab is open.

## License

Underlay is free to use, change and share under the [MIT license](LICENSE). It uses SwiftTerm and Sparkle, which have their own; see [THIRD_PARTY_LICENSES.md](THIRD_PARTY_LICENSES.md).
