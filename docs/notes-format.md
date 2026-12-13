# Notes file format, version 1

Underlay's Notes panel, the Margin Stickies editor extension and any other tool share these files. Any tool may read
and write them if it follows the rules below. This page is complete on its own: nothing else is needed to implement it.

There are two kinds of note:

- **Coding notes** belong to a project and are tied to a file and line in it.
- **General notes** are not tied to any code.

## Files

| File | Holds |
|---|---|
| `<project folder>/.underlay-notes.json` | That project's coding notes |
| `<shared folder>/notes.json` | General notes |
| `<shared folder>/projects.json` | The project folders to look in |

The shared folder is:

| System | Shared folder |
|---|---|
| macOS | `~/Library/Application Support/Underlay` |
| Windows | `%APPDATA%\Underlay` |
| Linux and others | `$XDG_DATA_HOME/underlay`, or `~/.local/share/underlay` if that is not set |

A missing file means no notes. Create files and the shared folder only when there is something to write.

A tool that adds a note to a project also adds the folder to `projects.json`, so that Underlay finds it. Underlay runs
only on macOS, so tools on other systems skip `projects.json`.

Nothing adds the notes file to `.gitignore`: whether to commit it is the project's choice.

## Notes files

Both notes files have the same shape:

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
    },
    {
      "id": "0b9c7f0e-3a51-4f2e-8a57-5f0f5a3f9d22",
      "text": "Set the API key before the demo.",
      "created": "2026-12-12T20:20:00Z",
      "updated": "2026-12-12T20:20:00Z",
      "completed": "2026-12-13T09:00:00Z",
      "file": "config/settings.py",
      "line": 7
    }
  ]
}
```

| Field | Required | Meaning |
|---|---|---|
| `id` | yes | Unique in the file, never changes. Any non-empty string; new notes get a lowercase UUID. |
| `text` | yes | The note, as plain text. May have several lines, separated by `\n`. |
| `created` | yes | When the note was added. |
| `updated` | yes | When a person last changed the text or pinned the note to another place. See [Times](#times). |
| `completed` | no | When the note was marked complete. **No `completed` field means the note is open.** |
| `file` | coding notes | Path from the project folder, with `/` between parts. Never absolute, never with `..`. |
| `line` | coding notes | Line number, starting at 1. |
| `lineText` | no | The text of that line when the place was last recorded. See [Finding the line](#finding-the-line). |

A note with a `file` is a coding note. A note without one is a general note and has no `line` or `lineText` either.

The kind depends on the `file` field, not on which file the note is stored in. Tools write general notes to the shared
`notes.json`. If a general note turns up in a project's file anyway, show it with the general notes and leave it where
it is. A `file` in the shared `notes.json` has no project to belong to, so ignore the place and show the note as general.

### Times

Times are UTC, as `YYYY-MM-DDTHH:MM:SSZ`, with no fractions of a second.

| What happens | `updated` | `completed` |
|---|---|---|
| The text is edited | now | unchanged |
| A person pins the note to another line or file | now | unchanged |
| The note is completed | unchanged | now |
| The note is reopened | unchanged | field removed |
| A tool records where the line went after code around it changed, or after its file was renamed | unchanged | unchanged |

The last row matters for lists sorted by `updated`: adding an import at the top of a file must not bring every note in
that file to the top.

### Deleting

Deleting a note removes it from the list. Complete and delete are different: a completed note stays in the file until
someone deletes it. When the last note goes, the file stays, with an empty list.

## `projects.json`

```json
{
  "version": 1,
  "projects": ["/Users/me/Studio/app"]
}
```

Absolute folder paths with no slash at the end, each once. A folder that does not exist right now is skipped, not
removed. Rules 1 to 6 apply to this file too.

## Finding the line

Code moves while no tool is watching, so `line` can be out of date. `lineText` is how to find the line again.

Lines end with `\n` or `\r\n`. `lineText` is the line without the spaces and tabs at its start and end. Remove the same
characters from each line before comparing, and compare exactly, including upper and lower case.

1. If line `line` reads `lineText`, use it.
2. Otherwise use the nearest line that does. If one above and one below are equally near, use the one above.
3. If no line does, or there is no `lineText`, use `line`, or the last line if the file is now shorter.

Examples, for a file whose lines are `a`, `b`, `c`, `b`, `d`:

| `line` | `lineText` | Use line | Why |
|---|---|---|---|
| 2 | `b` | 2 | It still matches |
| 3 | `b` | 2 | 2 and 4 are equally near, so the one above |
| 5 | `b` | 4 | The nearest match |
| 1 | `x` | 1 | No match |
| 9 | `x` | 5 | No match, and the file is shorter |
| 9 | `b` | 4 | The nearest match to where line 9 would be |
| 3 | *(none)* | 3 | Nothing to look for |

Looking does not change the file. A tool that follows edits as they happen (an editor) may record the new `line` and
`lineText` when the code is saved.

Leave `lineText` out when:

- **The line is blank.** Treat an empty `lineText` as missing.
- **The line could hold a secret.** See rule 9.

## Rules

1. **UTF-8 JSON**, indented by two spaces, with new notes at the end of the list and a line break at the end of the
   file. Write `/` as `/`, not `\/`, and keep fields in the order they were found if your JSON library can, so that a
   change to one note is a small change in version control. This is only about tidiness: accept any valid JSON, in any
   order and layout.
2. **Keep what you don't know.** Fields this page does not list stay as they are when a file is rewritten. This applies
   to the file as well as to each note.
3. **Change one note at a time.** Read the file again right before writing, change only your note (found by `id`), then
   write. This keeps a note that another tool has just added.
4. **Write atomically:** to a temporary file in the same folder, then rename it over the old one. Watch the folder
   rather than the file, since the file is replaced.
5. **Never overwrite a file you can't read.** If it is not valid JSON, or `version` is not a whole number of 1 or more,
   or the list is missing, show the problem and leave it alone. If only one note is wrong (no `id`, or no `text`), skip
   that note and keep it in the file. A coding note whose `line` is missing or less than 1 is shown at line 1.
6. **A higher `version` is read-only** for a tool that does not know it. New optional fields do not raise the version,
   because of rule 2.
7. **Find lines that moved** as described in [Finding the line](#finding-the-line).
8. **Don't trust paths.** The file may come from someone else's project. Ignore the place of a note whose `file` is
   absolute, contains `..`, or leads outside the project folder through a link. Never run it as a command. Show `text`
   as plain text, not as HTML or Markdown.
9. **Don't copy secrets.** The notes file is often committed when the file it points to is not, and "set the API key
   here" is exactly the kind of line people pin notes to. Leave `lineText` out when the file is an environment or key
   file (`.env`, `.env.local`, `*.pem`, `*.key`) or the line looks like it assigns a password, token or key. If in
   doubt, leave it out: the note still has its line number. Remove an old `lineText` if the line has since become one
   of these.

## For Swift

These are the points where Foundation's defaults differ from the rules above:

- `Codable` structs drop fields they don't declare, which breaks rule 2. Change the parsed JSON (`JSONSerialization` with
  `.mutableContainers`, or a `JSONValue` enum) and decode structs from it only for display.
- Use `.prettyPrinted`, `.withoutEscapingSlashes` and `.sortedKeys` when writing. `JSONSerialization` does not keep the
  order of fields, and without `.sortedKeys` it can change on every write.
- `ISO8601DateFormatter` with its default options reads and writes the time format.
- `Data.write(to:options:)` with `.atomic` covers rule 4's temporary file and rename.

## Changes from Underlay's first draft

Underlay's repository has a first draft of this page (commit `00cf76c`, December 12, 2026). Files that follow the draft
are valid here, so the version is still 1. This page should replace it. The differences:

| Change | Why |
|---|---|
| New optional field `completed` | The draft had no way to complete a note |
| `updated` does not change when a tool only follows a line that moved | An editor does this often, and Underlay sorts by the newest change |
| Equally near lines: use the one above. Blank lines have no `lineText`. Exact trimming | The draft left these open, so two tools could pick different lines |
| Rule 9, leaving secrets out of `lineText` | `lineText` could copy an API key into a committed file |
| What to do with a single broken note, or a note in the wrong file | The draft covered only files that can't be read at all |
| Shared folder for Windows and Linux | The extension runs there too |
