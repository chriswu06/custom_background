# Browser: two tabs side by side (design)

Status: **approved 2026-12-15** ("Both ways to start a split … Your design sounds right, run with it").

## Why

To keep one page in view (docs, a chess analysis, a recipe) while using another, without switching tabs. Both sides are full pages
that can be used, not just read.

## What the user sees

- **Starting a split, two ways (both asked for):**
  - **Pair two open tabs:** right-click a tab that isn't the chosen one, and choose **Show Beside Current Tab**. It goes to the right
    of the chosen tab, and the two become a pair.
  - **A new page beside the current one:** the split button beside + (and **Open New Tab Beside** in a tab's right-click menu)
    opens an empty page on the right, with the keyboard in the address field.
- **The strip:** a pair is one wide chip with both titles and a thin divider between them, and it shows once there are two tabs. Choosing
  it shows both pages.
- **The active side:** the side last clicked or typed into, marked by a faint accent outline. The address field, back, forward,
  reload or stop, ⌘L, ⌘W and "Open in Browser" act on it. The window title follows it too.
- **Closing:** closing one side (⌘W on it, or its close button in the chip) turns the other back into a normal tab. **Separate Tabs** in
  the chip's menu makes the two normal tabs again, side by side on the strip.
- **The divider** between the pages can be dragged. Each side stays at least 320 pt wide, and a double-click returns it to half and half.
  If the panel is too narrow for two sides of 320 pt, only the active side is shown until it's wide enough again.
- **Links** that a page opens in a new tab open as a normal tab after the pair.
- **Translucent** shows both pages.
- **Keep tabs** also saves which tabs are paired and the divider's place, so a split comes back at the next start.
- **Limits:** two pages per pair, and no split inside a split. There may be several pairs on the strip.
- ⌘1 to ⌘9, ⌃Tab and ⌃⇧Tab count a pair as one place on the strip.

## Approaches

1. **Pairs in the tab order (chosen).** Tabs stay as they are; a pair is two tab ids joined on the strip. Choosing either one shows the
   pair, and the tab that was chosen is the active side. The address field and saving keep working on "the chosen tab", so almost
   nothing that exists changes.
2. **A split mode of the panel**, where the right side shows any tab. It's simpler to draw, but tabs would then be in two places at
   once, and the strip, ⌘W and Keep Tabs would all need special cases.
3. **Two independent browsers in the panel**, each with its own tabs. That's too much for a panel, and it would double the controls.

## Rules for the builder

- The pairs live in UnderlayCore, so they can be tested: the order, moving a tab next to its partner, removing one side, separating, ⌘number
  over pairs, and the saved form. The saved form stays readable by the version before it, which ignores the pair fields.
- Each page keeps its own WKWebView. Showing a pair puts both views in an `HSplitView`-like layout of our own (a draggable divider).
- The builder decides: the split button's symbol, how the chip draws two titles, the outline's exact look, and any keyboard shortcut
  for a split (none is required).

## Also

The plans' Browser section lists search with Google, DuckDuckGo or Bing. Correct it to Brave (the default), Google and DuckDuckGo.
