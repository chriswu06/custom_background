# Underlay

A Mac menu bar app that puts your Google Calendar week on the desktop, behind your icons and windows. One shortcut brings
it to the front, with more panels beside it.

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

## Three modes

⌥⌘K goes from one to the next. The menu bar icon has them too.

| Mode | What you see |
|---|---|
| Invisible | Nothing |
| Translucent | The calendar just above the wallpaper, or the last tab if it is a calm one, such as Notes (Settings → Appearance → Background shows). Clicks go through it. |
| Front | The last panel you used, above all windows. This is where you edit, move and resize. |

In Front, ← and → switch panels while you aren't typing; ⌃⌥← and ⌃⌥→ always do. To write in a panel, click it or just start typing. All of these can be changed in Settings →
Shortcuts. Settings → Panels turns panels on and off and sorts them. Tabs that have no room in a narrow window are in the … menu at the end of the icons.

**Switching tabs from any app:** hold ⌥⇥ for a wheel in the middle of the screen, point at a tab or flick in its direction, and let go. Or tap ⌥⇥, then click a tab or press 1 to 8. ⌥⇥
twice, or ⇧⌥⇥, lists every tab and filters while you type. The wheel has the 8 tabs you use most, chosen once a day; right-click a tab's icon, or use
Settings → Panels → Tab Wheel, to pin, swap or remove them.

**Quick capture:** ⌃⌥N opens a small window over any app for a note or a Google task. ⇥ changes between the two, Return saves, ⇧Return starts a new
line. Esc closes it and keeps the text for the next time. For a task, the first line is the title.

In Front, scenes of the season rest on the panel icons and stand along the bottom edge of the window. They never cover anything or take a click.
Settings → Appearance changes or removes them.

## Panels

| Panel | What it does | What it needs |
|---|---|---|
| Calendar | Google Calendar and Google Tasks, with editing. Events with a place can show when to leave, with a click to the route | Your own Google client file, see below. For when to leave, an address in Settings → Panels → Calendar |
| Apps | Opens the apps on this Mac | – |
| Notes | General notes, and coding notes tied to a line in a project ([file format](docs/notes-format.md)) | VS Code, to open a note's line |
| Journal | One entry per day, beside that day's calendar | – |
| Messages | Reads your conversations, sends texts, pictures and files, reacts and edits through the Messages app. Attach with the paperclip, by dropping or by pasting; react with the smiley or a right-click on a text | Full Disk Access; Contacts, for names; control of Messages, asked for with the first text you send; and Accessibility for reactions and edits |
| Calls | Recent and missed calls, and starting one through Phone or FaceTime, whose window is hidden once the call is placed | Full Disk Access and Contacts, as for Messages. For phone calls, your iPhone with "Calls on Other Devices" turned on |
| Gmail | Gmail's own web page, with the number of unread mails on the tab | Your Google account, signed in there |
| Slack | Slack's own web page, with a badge on the tab | Your Slack workspace, signed in there |
| Drive | Google Drive's own web page with your recent Docs, Sheets, Slides and other files, which open in the tab | Your Google account, signed in there. Gmail and Drive share the sign-in |
| Maps | Waze's own web page, with the traffic and the way to a place | Your location if you want it, which macOS asks about once |
| Browser | A web page with back, forward and an address field, which also searches | Nothing |
| Habits | A few daily things to tick, with the days before, streaks, and a whole year of each behind its arrow | – |
| Screen Time | How long each app was in front today | Choose "Start"; until then nothing is counted |
| Clipboard | What you copied, to copy again or delete | Choose "Start"; until then nothing is recorded |
| GitHub | Pull requests that wait for your review, your own with their checks, the latest builds and your issues. Its second part is the whole GitHub website | For the overview, GitHub's command line tool: `brew install gh`, then `gh auth login`. For the website, signing in there |
| Files | Pinned and recent files and folders, and a search by name. Drop something on it to pin it | Spotlight, which is on unless you turned it off |
| Weather | Now, the next 24 hours and seven days, from [Open-Meteo](https://open-meteo.com) | Your location, or a city which you look up in the tab |
| News | Headlines by topic, each mixed from several sources, and from single sources, looked up every four hours; a click opens the story in the tab. Hidden during the work rounds of Focus | The topics and sources, which you choose in the tab |
| Focus | A timer with rounds of work and breaks. During a round, badges and alerts are held back; its end says how many there were | – |
| Photos | The Photos library on this Mac, only to look at | Choose "Show My Photos…" and allow access |
| Calculator | Calculations, graphs, variables with sliders | – |
| Terminal | Your shell in tabs: ⌘T new, ⌘W close, ⌘+ ⌘− ⌘0 text size. `code .` opens the folder in the VS Code panel, `code --vscode .` in VS Code itself | – |
| VS Code | The real editor, through VS Code's own local server | VS Code. The first time, you accept Microsoft's terms for the server, which VS Code then downloads. |
| Claude | Chat, and the list of your Claude Code sessions. "Duet" shows Claude Duet's own web page | [Claude Code](https://code.claude.com) 2.1.259 or later, signed in. For Duet, your Claude account, signed in there |
| Spotify | Plays and browses Spotify, with lyrics from [LRCLIB](https://lrclib.net) | The Spotify app for playback; for the rest, your own Client ID (Settings → Panels → Spotify lists the steps) and Premium |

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
- Habits are in `~/Library/Application Support/Underlay/habits.json`.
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
  the tab, it shows the picture of FaceTime's window and no other, and keeps nothing.
- The Photos panel only looks at your library. Originals kept in iCloud are downloaded by macOS when you open, copy or drag one.
- The Claude and VS Code panels run the tools you installed, which follow their own privacy rules.

## License

Underlay is free to use, change and share under the [MIT license](LICENSE). It uses SwiftTerm and Sparkle, which have their own; see [THIRD_PARTY_LICENSES.md](THIRD_PARTY_LICENSES.md).
