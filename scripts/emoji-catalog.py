#!/usr/bin/env python3
"""Writes Sources/UnderlayCore/Messages/EmojiCatalogData.swift from Unicode's emoji-test.txt, the list of every emoji in the order of an emoji keyboard.

    curl -sSfLO https://unicode.org/Public/emoji/16.0/emoji-test.txt
    python3 -I scripts/emoji-catalog.py emoji-test.txt

Only a version that macOS shows: 16.0 is in macOS 15.4 and later. Emoji that are only a skin tone of another one are kept with that one, as
its five tones. Those with two different tones, such as two people holding hands, are left out. The file is under the Unicode License v3,
see THIRD_PARTY_LICENSES.md.
"""
import re
import sys

TONES = ["light skin tone", "medium-light skin tone", "medium skin tone", "medium-dark skin tone", "dark skin tone"]
LINE = re.compile(r"^([0-9A-F ]+?)\s*;\s*fully-qualified\s*#\s*(\S+)\s+E[0-9.]+\s+(.+)$")


def main(path):
    version, groups, group = None, [], None
    by_name = {}
    for raw in open(path, encoding="utf-8"):
        raw = raw.rstrip("\n")
        if raw.startswith("# Version:"):
            version = raw.split(":", 1)[1].strip()
        if raw.startswith("# group:"):
            name = raw.split(":", 1)[1].strip()
            group = None if name == "Component" else (name, [])
            if group:
                groups.append(group)
            continue
        found = LINE.match(raw)
        if not found or group is None:
            continue
        codes, name = found.group(1), found.group(3)
        text = "".join(chr(int(code, 16)) for code in codes.split())
        base, _, tone = name.partition(": ")
        if tone in TONES and base in by_name:
            by_name[base]["tones"][TONES.index(tone)] = text
            continue
        if "skin tone" in name:
            continue
        entry = {"text": text, "name": name, "tones": [None] * 5}
        by_name[name] = entry
        group[1].append(entry)

    lines = []
    for name, entries in groups:
        lines.append("#" + name)
        for entry in entries:
            tones = entry["tones"] if all(entry["tones"]) else []
            lines.append("\t".join([entry["text"], entry["name"]] + ([" ".join(tones)] if tones else [])))
    body = "\n".join(lines)
    assert '"""#' not in body
    count = sum(len(entries) for _, entries in groups)
    out = f"""// Made by scripts/emoji-catalog.py from Unicode's emoji-test.txt, version {version}. Don't change it by hand.
// Unicode License v3, see THIRD_PARTY_LICENSES.md.

extension EmojiCatalog {{
    /// {count} emoji. A line with # names a group; the others are the emoji, its name, and its five skin tones if it has them.
    static let data = #\"\"\"
{body}
\"\"\"#
}}
"""
    with open("Sources/UnderlayCore/Messages/EmojiCatalogData.swift", "w", encoding="utf-8") as file:
        file.write(out)
    print(f"{count} emoji in {len(groups)} groups, version {version}")


if __name__ == "__main__":
    main(sys.argv[1])
