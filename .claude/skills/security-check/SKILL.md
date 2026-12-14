---
name: security-check
description: Use when preparing a release of Underlay, after adding a panel, web page, permission, package, background program or file format to it, or when asked whether Underlay is secure or whether other programs could use its permissions.
---

# Security check of Underlay

Underlay can read Messages and calls (Full Disk Access), contacts, photos, the location and the clipboard. So the question is always the same:
**who else could reach that through Underlay, or make Underlay act for them?** An answer counts when it was tried, not when the code looks right.

## 1. What a machine can find

```sh
scripts/build-app.sh            # or APP=/some/folder/Underlay.app scripts/build-app.sh, next to the running app
scripts/security-check.sh       # or with the path of the app
```

- `FAIL`: fix it, then run it again.
- `LOOK`: read the report yourself. If it doesn't concern Underlay, add it to `SETTLED` in the script **with the reason**.
- A new check goes into the script only after it has failed on a copy that was broken on purpose. Two of its checks first said "ok" for an unprotected app.

## 2. What changed since the last check

The last one is the newest line under "Security checks" in `docs/superpowers/specs/2026-12-12-underlay-additions-design.md`, with its commit.

```sh
git diff <commit>.. -- Sources scripts Package.swift Package.resolved
```

Answer each question for that diff. "Doesn't apply" is an answer; leaving one out isn't.

| If the change… | Ask | Try |
|---|---|---|
| starts a program | Does it go through `ChildProgram`, so that it doesn't get Underlay's permissions? Could a name or path from outside become an option or a command? | `responsible_process(pid)` is its own pid |
| opens a link or file | Who wrote it? Links of others go through `isSafeLink` | a `file:`, `x-apple.systempreferences:` and `javascript:` link |
| shows a web page | Whose cookies does it share? Where do links, pop-ups and downloads go? What can the page ask Underlay? Does only the right site and only its main frame get an answer? | the same request from another site, and from a frame |
| reads something others can write (feeds, projects, invitations, answers of servers) | What if it is huge, broken, a link to another file, or full of control characters? | each of these, as a test |
| writes a file | Who can read it? Is a secret or someone else's message in it? Can a project make Underlay write outside of it? | `ls -le`, and a symbolic link in its place |
| listens on a port | Only on 127.0.0.1, and only with a secret? | a request without the secret |
| sends something away | To whom, how exact, and did the user agree to that? Does the README's "Privacy" say so? | compare with the README |
| needs a permission | Is it asked for at the click that needs it? Is it in `scripts/Underlay.entitlements` and in Settings → Permissions? | – |
| logs something | No names, texts, addresses, tokens | `grep -rn --include='*.swift' 'Logger\|NSLog\|print(' Sources` |
| adds or updates a package | Why this one? What does it start, open and download by itself? | read its release notes |

## 3. Trying it safely

- Never with the user's running Underlay, messages, contacts or accounts. `--demo` has made-up content. `--demo --snapshot FILE --panel weather` pictures one tab without showing a window.
- Copies are never signed with the certificate "Underlay Local Signing": they would get its permissions.
- A test of an update needs a key of its own, never the real one, and an app with another bundle identifier. Delete both afterwards.

## 4. Writing it down

For each finding: what could happen and to whom, how it was shown, the fix, and the test that keeps it fixed. Then add the line with the date and the commit under "Security checks" in
the spec, with what was **not** checked. Tell the user about those and about what only they can decide.
