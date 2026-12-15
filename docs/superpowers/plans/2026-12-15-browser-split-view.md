# Browser split view Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Two Browser tabs can be paired and shown side by side, with a draggable divider, an active side that the controls act on, and
pairs kept across restarts.

**Architecture:** Pairs live in `TabOrder` (UnderlayCore), so ordering, closing, numbering and saving are pure and tested. `BrowserModel`
exposes the pair that is shown and the strip's places. `BrowserPanel` draws two `WebPageView`s with a divider, and a pair chip on the strip.

**Tech Stack:** Swift 6, SwiftUI + AppKit, WebKit, Swift Testing.

**Spec:** `docs/superpowers/specs/2026-12-15-browser-split-view-design.md`

## Global Constraints

- Two pages per pair, no split inside a split. Each side is at least **320 pt**; narrower than that, only the active side shows.
- Double-clicking the divider returns it to **0.5**. A stored divider is clamped to 0.2…0.8.
- Menu copy is exact: **Show Beside Current Tab**, **Open New Tab Beside**, **Separate Tabs**.
- The saved tabs stay readable by the previous version, which ignores unknown keys. A bad saved pair is dropped, not trusted.
- UnderlayCore has no AppKit.

## Review Focus

- Closing the active side of a shown pair: the other side becomes a normal, chosen tab, and its page stays on screen.
- A new tab (⌘T, or a link opened in a new tab) while a pair is chosen goes after the pair, never between its sides.
- ⌘1–⌘9 and ⌃Tab count a pair as one place, and land on the side that was active.
- Saved pairs whose indices don't fit (out of range, not neighbors, a tab in two pairs) are dropped on restore.
- A panel too narrow for 2 × 320 pt shows only the active side, and dragging can't push a side under 320 pt.

---

### Task 1: Pairs in `TabOrder` and `SavedTabs`

**Files:**
- Modify: `Sources/UnderlayCore/Web/BrowserTabs.swift`
- Test: `Tests/UnderlayCoreTests/BrowserTabsTests.swift`

**Interfaces:**
- Produces, on `TabOrder<ID>`:
  - `struct Pair: Equatable, Sendable { first: ID; second: ID; active: ID; divider: Double }`
  - `enum Place: Equatable, Sendable { case single(ID), pair(Pair) }`
  - `private(set) var pairs: [Pair]`, `var places: [Place]`
  - `func pair(of id: ID) -> Pair?`
  - `mutating func pair(_ id: ID, beside other: ID) -> Bool`: moves `id` right after `other` and pairs them; keeps `selected`. False if
    the two are the same, unknown, or either is already paired.
  - `mutating func addBeside(_ id: ID) -> Bool`: inserts `id` right after the chosen tab, pairs them, chooses `id`. False if nothing is
    chosen or the chosen tab is paired.
  - `mutating func separate(_ id: ID)` and `mutating func setDivider(_ fraction: Double, for id: ID)` (clamped 0.2…0.8).
  - Changed: `add` goes after the chosen tab's whole place; `select` sets the pair's `active`; `remove` drops the pair and, if the removed
    tab was chosen and paired, chooses its partner; `id(forNumber:)` and `neighbor(after:)` go by places and give a pair's `active`.
- Produces, on `SavedTabs`: `struct SavedPair: Codable, Equatable, Sendable { first: Int; divider: Double }` (the second is `first + 1`),
  `private(set) var pairs: [SavedPair]`, `init(tabs:selected:pairs:)` with `pairs` defaulting to `[]`.

- [ ] **Step 1: Write the failing tests** in `BrowserTabsTests`:
  - `pairingMovesTheTabBesideTheOtherAndKeepsTheChoice`: ids [1,2,3], chosen 1; `pair(3, beside: 1)` → true, ids [1,3,2], selected 1,
    `pair(of: 3)?.first == 1`.
  - `aPairCannotBePairedAgain`: after the above, `pair(2, beside: 3)` and `pair(1, beside: 2)` → false.
  - `newBesideIsChosenAndActive`: ids [1,2], chosen 1; `addBeside(9)` → ids [1,9,2], selected 9, `pair(of: 1)?.active == 9`.
  - `newTabGoesAfterThePair`: pair (1,9), chosen 1; `add(5)` → ids [1,9,5,2].
  - `closingAPairedChosenTabChoosesItsPartner`: pair (1,9), chosen 9; `remove(9)` → selected 1, `pairs.isEmpty`.
  - `separatingKeepsBothTabsAndTheChoice`.
  - `numbersAndNeighborsCountAPairAsOnePlace`: ids [1,9,2] with (1,9) paired, active 9; `id(forNumber: 1) == 9`, `id(forNumber: 2) == 2`,
    from chosen 2 `neighbor(after: true) == 9`.
  - `dividerIsClamped`: `setDivider(0.05, …)` → 0.2; `setDivider(0.95, …)` → 0.8.
  - `savedPairsRoundTripAndBadOnesAreDropped`: pairs at 0 survive `SavedTabs(data)`; first out of range, first == last index, or two pairs
    sharing a tab ([0, 1]) keep only the valid ones; JSON without `pairs` decodes with `pairs == []`.
- [ ] **Step 2:** `swift test --filter BrowserTabsTests`. Expected: these fail to compile.
- [ ] **Step 3:** Implement the interfaces above. `pairs` is kept in strip order; validation in `SavedTabs.init` drops pairs whose
  `first` or `first + 1` is outside the kept tabs or already used.
- [ ] **Step 4:** `swift test --filter BrowserTabsTests`. Expected: all pass.
- [ ] **Step 5:** Commit `feat: Browser tab pairs in the tab order and the saved tabs`.

### Task 2: The model and the panel

**Files:**
- Modify: `Sources/Underlay/Panels/Browser/BrowserModel.swift`, `Sources/Underlay/Panels/Browser/BrowserPanel.swift`
- Create: `Sources/Underlay/Panels/Browser/SplitPages.swift`

**Interfaces:**
- Consumes: Task 1.
- Produces, on `BrowserModel`:
  - `enum BrowserPlace: Identifiable { case single(BrowserTab), pair(BrowserTab, BrowserTab) }`
  - `places: [BrowserPlace]`
  - `shownPair: (first: BrowserTab, second: BrowserTab)?`
  - `canSplit: Bool`
  - `showBesideCurrent(_:)`, `newTabBeside()`, `openNewTab(beside:)`, `separate(_:)`, `reload(_ tab:)`
  - `divider: Double` (get/set, for the shown pair)
- `loadSelectedIfNeeded()` also loads the partner of the chosen tab. `save()` writes pairs; `restore()` re-pairs them and sets dividers.

- [ ] **Step 1:** Model changes as above. A new tab beside the current one raises `focusCount`.
- [ ] **Step 2:** `SplitPages` (SwiftUI) takes the model and the shown pair:
  - Lays out two sides with `GeometryReader`, the 7 pt divider area between them with a 1 pt line, and the resize cursor on hover.
  - A `DragGesture` sets `model.divider`, keeping each side ≥ 320 pt; a double-click sets 0.5.
  - The active side has a 2 pt accent outline at 60% that doesn't take clicks.
  - A click anywhere in a side chooses that tab. This uses an `NSEvent` local monitor for `.leftMouseDown`, in a small
    `NSViewRepresentable` behind each side, because the web view eats the click.
  - Under 2 × 320 + 7 pt, it shows only the active side.
  - Each side's content (page, kept-tab spinner, failure message with Try Again calling `reload(tab)`, or "Nothing is open") comes from one
    shared `pageContent(for:)`, which the single-page view uses too.
- [ ] **Step 3:** `BrowserPanel`:
  - A split button (`rectangle.split.2x1`, "Open New Tab Beside") after +, enabled when `canSplit`.
  - The strip iterates `places`; a pair is two `TabChip`s in one rounded background, with a 1 pt divider. The active half is the
    chosen one.
  - Chip menus:
    - **Show Beside Current Tab**: on an unpaired tab that isn't chosen, while the chosen tab is unpaired.
    - **Open New Tab Beside**: on an unpaired tab.
    - **Separate Tabs**: on a paired tab.
  - The ⌘1–⌘9 and ⌃Tab shortcuts are disabled when `places.count < 2`.
- [ ] **Step 4:** `swift build` passes; then `scripts/build-app.sh`. Check in the demo panel (Settings demo, never the user's running
  Underlay or tabs): a pair shows both pages, clicking a side moves the address field to it, dragging stops at 320 pt, a double-click
  centers the divider, ⌘W on one side leaves the other full width.
- [ ] **Step 5:** Commit `feat: two Browser tabs side by side`.

### Task 3: Docs

**Files:** `docs/superpowers/specs/2026-12-12-underlay-additions-design.md`, `README.md`

- [ ] **Step 1:** Plans → Browser:
  - Add a **Side by side** bullet (asked for 2026-12-15) summarizing the spec.
  - Change "Google, DuckDuckGo or Bing †" to "Brave Search (the default), Google or DuckDuckGo, chosen in Settings".
- [ ] **Step 2:** README: the Browser paragraph and the shortcuts row mention the split.
- [ ] **Step 3:** `swift test` passes in full. Commit `docs: the Browser's side by side tabs; search list corrected`, then push.
