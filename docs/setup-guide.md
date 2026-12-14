# Setting up Underlay

You need a Mac with macOS 14 or later. Only the calendar needs an account; every other panel can be left out in Settings → Panels.

## Install

1. Download `Underlay-….zip` from the [newest release](https://github.com/chriswu06/custom_background/releases/latest), open it, and move
   Underlay to your Applications folder.
2. Open Underlay. It isn't signed by Apple yet, so macOS refuses the first time. Go to **System Settings → Privacy & Security**, scroll down
   to the note about Underlay, and click **Open Anyway**. Only do this with a copy from the page above.
3. Underlay has no Dock icon. Its calendar icon is in the menu bar, and ⌥⌘K brings the panels to the front.
4. Turn on **Settings → General → Launch at login** if you want its alerts all day.

## What each part asks for

Nothing is asked until you use the part that needs it. **Settings → Permissions** shows what is on.

| For | Allow | Where |
|---|---|---|
| Calendar and tasks | Your own Google client file | [README](../README.md#connecting-google) |
| Messages and Calls, reading | Full Disk Access | System Settings → Privacy & Security → Full Disk Access. If Underlay isn't listed, add it with +. |
| Names in Messages and Calls | Contacts | Choose "Show Names from Contacts…" in one of them |
| Sending a text | Control of Messages | macOS asks with the first text |
| Phone calls | "Calls on Other Devices" on your iPhone | iPhone Settings → Apps → Phone |
| Gmail, Slack | Signing in on their own page in the tab | Settings → Panels signs out again |
| Photos | Photos | Choose "Show My Photos…" |
| Clipboard | Usually nothing | Choose "Start" |
| Weather where you are, and Maps | Location | Choose "Use My Location" in Weather, or the location button in Maps |
| Alerts | Notifications | macOS asks with the first one |
| Spotify | Your own Client ID, and Premium | Settings → Panels → Spotify lists the steps |
| Claude, VS Code | The tools themselves | [README](../README.md#panels) |

Full Disk Access is a lot to give: macOS has no smaller permission for reading messages and calls. Without it only those two lists and their
alerts are missing.

## Only Underlay's alerts

To get each alert once, turn off the original apps in **System Settings → Notifications**, after you have seen Underlay's own arrive. From
then on nothing announces a text, call or event while Underlay isn't running.

## Updates

**Settings → General → Check for Updates…** looks for a new version and installs it. Because Underlay isn't signed by Apple, macOS can treat the
new version as another app and turn its permissions off. If a panel says that it needs access although you gave it, select Underlay in the
list in System Settings, remove it with −, and add it again.

## Removing it

Quit Underlay and move it to the Trash. Its own data is in `~/Library/Application Support/Underlay`, which includes your journal and general
notes, and in `~/Library/Preferences/local.underlay.Underlay.plist`. Sign-ins are in the Keychain, under names that start with "local.underlay".
