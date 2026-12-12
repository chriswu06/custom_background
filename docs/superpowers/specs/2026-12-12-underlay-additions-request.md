# Underlay additions: the request

Status: requested 2026-12-12, not yet designed or planned. Starts after the calendar plan
(`../plans/2026-12-11-desktop-calendar-overlay.md`) is finished. The text below is the request as given.

## Calendar window

- Locked in place by default. It can be dragged only in Front mode, and it locks again when it leaves Front,
  remembering where it was put.
- Never off screen: on drop, and whenever a display is added, removed or changes size, snap it fully back inside
  the visible screen area. Add a menu bar item that resets its position.
- Keep ⌥⌘K as the default shortcut, and add a setting that lets the user pick their own.
- Desktop widgets: in Translucent mode the calendar sits above macOS desktop widgets, with clicks passing through
  it. In Invisible mode the widgets show as usual.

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
