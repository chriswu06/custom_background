# Underlay additions: the request

Status: requested 2026-12-12, not yet designed or planned. Starts after the calendar plan
(`../plans/2026-12-11-desktop-calendar-overlay.md`) is finished. The text below is the request as given.

## Calendar window

- Locked in place by default. It can be dragged only in Front mode, and it locks again when it leaves Front,
  remembering where it was put.
- Never off screen: on drop, and whenever a display is added, removed or changes size, snap it fully back inside
  the visible screen area. Add a menu bar item that resets its position.
- Keep ⌥⌘K as the default shortcut, and add a setting that lets the user pick their own.
- Desktop widgets: replaced by item 1 of the second message below.

## New panels, switched with the left and right arrow keys once the app is in Front mode

1. Terminal: a full built-in terminal.
2. Messages: read and send iMessage and SMS (Full Disk Access for reading). Reactions and edits are also wanted.
   There's no public API for them, so try automating the Messages app through Accessibility and say plainly which
   parts work.
3. VS Code: real VS Code running locally (for example code-server or openvscode-server) shown in a web view inside
   the panel.
4. Claude: both a chat with Claude and a view that shows and starts Claude Code sessions.

## Distribution

The goal is for other people to use it too, through a GitHub release and later a Homebrew install. Keep that in
mind, but don't set up signing or Google verification yet.

## Second message (same day)

1. Desktop widgets: in Invisible mode, macOS desktop widgets show as usual. In Translucent and Front modes, hide the
   desktop widgets, and bring them back when switching to Invisible or quitting. This replaces the earlier note about
   the calendar sitting above widgets. If there's no reliable way to hide them, say so.
2. Translucent look: keep the current see-through look, with no blur.
3. Translucency slider in settings: it changes Translucent mode only, never Front, so ⌥⌘K always brings the calendar
   up at full strength. Its lowest setting is 10%. The menu bar icon can also open the calendar.
4. Messages reactions and edits: at launch, check whether the Accessibility automation still works, and hide those
   controls if it breaks, while reading and sending keep working. Add in-app updates (for example Sparkle) so fixes
   after a macOS update reach users automatically.
5. Settings window, with no separate profile:
   - Account: signed-in Google account, sign out, which calendars to show.
   - Appearance: light, dark or match the Mac; the translucency slider; 12 or 24 hour time; which day the week starts.
   - Shortcuts: change ⌥⌘K and the panel-switching keys.
   - Panels: turn Terminal, Messages, VS Code and Claude on or off, and set their order.
   - Permissions: show whether Full Disk Access and Accessibility are on, with a button to open each.
   - General: launch at login, check for updates.

Mode names in the request: Invisible = Hidden, Translucent = Desktop, Front = Front in the current code.

## Approval message (same day), which overrides the above where they differ

1. Translucent mode is a background layer: the calendar sits just above the wallpaper, with desktop widgets and all app
   windows above it. Clicks pass through to the desktop. Editing and dragging happen in Front.
2. Drop widget hiding entirely. Widgets are never hidden in any mode.
3. Keep today's background look (the current blur material). The translucency slider still applies to Translucent, from 10%.
4. New panel: Apps, for picking and opening apps on the Mac, in the panel list, its on/off and order settings, and the
   build order.

## Later messages (same day)

- Build the panels in parallel: once Parts 1 and 2 are done, build Terminal, Apps, VS Code and Claude at the same time,
  each with its own agent in its own git worktree, then merge them and run the full tests. Claude can start once
  Terminal's terminal view exists if it reuses it. Messages (trial first) and updates stay after that.
- One more panel: Notes. It holds general notes plus code notes from every project in one list; clicking a code note
  opens that file and line in VS Code. Store notes in one simple, documented notes file per project (for code notes)
  plus one for general notes, because a separate VS Code extension project later will read and write the same format
  to show sticky notes in the editor margin. Add Notes to the panel list, its settings, and the parallel panel batch.
  The extension itself is not part of this project.
- Add Google Tasks to the calendar: show tasks with due dates in the week view the way Google Calendar does, and let the
  user create, edit, complete, delete and move tasks between days and task lists, synced through the Google Tasks API.
  Note that the API stores due dates without a time. This needs the Tasks scope and the Google Tasks API enabled in the
  user's Google Cloud project, so list those setup steps for the user. Put it right after the current calendar work,
  before the panel batch.
- New panel: Spotify. Start with now playing and controls (play, pause, skip, volume, artwork) through the Spotify
  desktop app's scripting, which needs no sign-in. Then add search, playlists and library through the Spotify Web API if
  it's workable, and tell the user what that needs (a Spotify developer app, Premium for playback control, and any
  limits on users). Add it to the panel list, settings and the parallel panel batch.
- Notes panel: two lists the user can switch between, General notes and Coding notes. Coding notes are the ones tied to a
  project file and line.
- Spotify panel design, approved: an iPod-inspired look with a click wheel for scrolling menus and volume, and keyboard
  typing for search. Cover everything the Spotify Web API allows: Search, Playlists (including creating and editing),
  Liked Songs, Albums, Artists, Podcasts, Queue, Now Playing and device switching. The user has Spotify Premium and wants
  search and playlists. Show Spotify's logo and album art unaltered, as Spotify's rules require, and don't copy Apple's
  logos. Lyrics, friend activity and DJ are out for now.
- Add lyrics to the Spotify panel after all: an optional Lyrics screen in the iPod menu, using LRCLIB (lrclib.net, free,
  no key). Use its time-synced lyrics to scroll along with the current position, fall back to plain lyrics, and show a
  clear "No lyrics found" otherwise. (This replaces "Lyrics … are out for now" above.)
- New panel: a full graphing calculator (if an earlier note just said "Calculator", this replaces it). It should handle
  everyday and scientific calculations, plot multiple functions with zoom and pan, show intersections, roots and points
  on the graph, and support variables with sliders. Add it to the panel list, settings and the parallel panel batch.
- Add Underlay notifications, after the panel merge: Underlay makes its own notifications from what its panels see (it
  can't read other apps' notifications). Kinds: Calendar and Tasks (upcoming events, tasks due today), Messages (new
  texts), Terminal (a long command finishing), Claude (a session finished or needs the user), Spotify (song changed, off
  by default). Show them in a notification feed inside Underlay and optionally as macOS alerts. Each kind gets its own
  switch in Settings, with separate toggles for the in-app feed and Mac alerts. To avoid duplicates with the original
  apps, Mac alerts for Calendar and Messages start off, and Settings explains that the user can turn off the original
  app's alerts in System Settings > Notifications if they prefer Underlay's.
- Four more approved additions:
  1. Notifications: the user wants only Underlay's notifications. He'll turn off the macOS notifications for Messages and
     Calendar himself, so make Underlay's own Mac alerts for Calendar and Messages default to on (not off).
  2. Photos tab: a viewer for his photos.
  3. Journal tab: one entry per day, stored locally on his Mac as files, shown alongside that day's calendar. Nothing goes
     to a server.
  4. Calls tab: recent and missed calls, one-click to start a call (handed off to FaceTime; phone calls via his iPhone),
     and missed-call notifications in Underlay's feed.
- Seasonal decorations on top of the panel tabs. Winter: snowmen, Christmas lights, snowflakes, rolling snowballs. Spring:
  rain, puddles, leaves/flowers. Summer and fall: your picks in the same spirit (e.g. sun, fireflies; falling leaves,
  pumpkins). Suggested defaults: the season follows the date automatically, small animations along the top of the tab bar
  that never cover content or block clicks, paused when Underlay is Invisible to save battery, and a switch in Settings →
  Appearance to turn them off or pick a season.
- A Clipboard tab listing everything he's copied, which he can scroll through, select items to delete, and copy any item
  again. Defaults I'd suggest unless you see a problem: stored only on his Mac; skip anything marked concealed or transient
  (password managers mark these); a cap on how many items are kept; a pause switch and Clear All.
