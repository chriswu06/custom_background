# Notes file format, version 1

Underlay's Notes panel and other tools (such as an editor extension) share these files. Any tool may read and write
them if it follows the rules below.

## Files

| File | Holds |
|---|---|
| `<project folder>/.underlay-notes.json` | That project's code notes |
| `~/Library/Application Support/Underlay/notes.json` | General notes |
| `~/Library/Application Support/Underlay/projects.json` | The project folders to look in |

A missing file means no notes. A tool that writes the first note in a project also adds the folder to `projects.json`.
Nothing adds the notes file to `.gitignore`: whether to commit it is the project's choice.

## Notes files

```json
{
  "version": 1,
  "notes": [
    {
      "id": "6f1c2a52-8d0e-4c0b-9d0e-0d7c2f1b5a11",
      "text": "Retry once before showing the error.",
      "created": "2026-12-12T20:15:00Z",
      "updated": "2026-12-12T20:15:00Z",
      "file": "Sources/App/Client.swift",
      "line": 42,
      "lineText": "throw ClientError.offline"
    }
  ]
}
```

| Field | Required | Meaning |
|---|---|---|
| `id` | yes | Unique in the file, never changes. Any non-empty string; Underlay writes lowercase UUIDs. |
| `text` | yes | The note, as plain text. May have several lines. |
| `created`, `updated` | yes | UTC times as `YYYY-MM-DDTHH:MM:SSZ`. `updated` changes when the text or the place does. |
| `file` | code notes | Path from the project folder, with `/` between parts. Never absolute, never with `..`. |
| `line` | code notes | Line number, starting at 1. |
| `lineText` | no | The text of that line without the spaces around it, from when the place was last set. |

A general note has no `file`, `line` or `lineText`.

## `projects.json`

```json
{ "version": 1, "projects": ["/Users/me/Studio/app"] }
```

Absolute folder paths, each once. A folder that does not exist right now is skipped, not removed.

## Rules

1. **UTF-8 JSON**, indented by two spaces, with new notes at the end of the list.
2. **Keep what you don't know.** Fields this page does not list stay as they are when a file is rewritten.
3. **Change one note at a time.** Read the file again right before writing, change only your note (found by `id`), then
   write. This keeps a note that another tool has just added.
4. **Write atomically:** to a temporary file in the same folder, then rename it over the old one. Watch the folder
   rather than the file, since the file is replaced.
5. **Never overwrite a file you can't read.** If it is not valid, show the problem and leave it alone.
6. **A higher `version` is read-only** for a tool that does not know it.
7. **Finding a line that moved:** if line `line` no longer reads `lineText`, use the nearest line that does. If none
   does, use `line`, or the last line if the file is now shorter. Looking does not change the file.
8. **Don't trust paths.** The file may come from someone else's project. Ignore the place of a note whose `file` is
   absolute, contains `..`, or leads outside the project folder through a link. Never run it as a command.
