# Animating Clay in Rive

Clay (Clayton, Clay for short) is Underlay's mole. He stands at the bottom right corner of Underlay's window, in Front and in
Translucent. This guide is for whoever animates him in Rive: what Underlay expects of the file, how to rig and time him, and how to
test a file in the running app without rebuilding it.

Underlay reads the names below from `Sources/UnderlayCore/Clay/ClayRive.swift` and times the idles in
`Sources/UnderlayCore/Clay/ClayDirector.swift`. Change a name or a number there and here together.

## What's in the kit

**Taken out of the repository on 2026-12-16**, with every other picture of Clay, until new art is made in Rive. Underlay draws a
plain gray stand-in in his place. The old kit is in git history (`git checkout a2f3192 -- Assets/Clay` brings it back) and in
`~/Downloads/Clay`. It held:

| Folder | What it was |
|---|---|
| `rive-kit/front`, `rive-kit/side` | Each part as its own trimmed PNG, numbered back to front, ready to import. |
| `rive-kit/positions.md` (and `.json`) | Where each part goes on the 400 × 620 artboard, its group, which outfit shows it, and its joint. |
| `rive-kit/glass/front`, `rive-kit/glass/side` | A rim for every part of his outline (`<part>-rim.png`), the same size and place as the part, for the glass look. See [Translucency](#translucency). |
| `rive-kit/glass/rim-<season>.png` | The edge and sheen of the whole glass Clay, 400 × 620. |
| `rive-kit/glass/glass-<season>.png` | The whole glass Clay per season, 400 × 620, as Underlay drew him without a file: the look to aim for. |
| `rive-kit/rough-idle-winter.riv` | A rough start, not made in Rive: see [A rough idle](#a-rough-idle). |
| `rig/front`, `rig/side` | The same parts uncropped at 400 × 620, so they line up when centered. Useful to check placement. |
| `still` | Clay dressed for each season, 400 × 620. Underlay showed these when there was no Rive file or nothing could move. |
| `sheets` | Turnaround, poses, expressions and outfits, for reference. |

## The file Underlay expects

| | Name | Notes |
|---|---|---|
| File | `clay.riv` | |
| Artboard | `Clay` | **400 × 620**, Clay's feet on the bottom edge, centered. Otherwise Underlay uses the first artboard. |
| State machine | `Clay` | On the artboard `Clay`. Otherwise the first one. A file with no state machine isn't played. |
| View model | `Clay` | Bound to the state machine, with the default instance. Underlay drives everything through it. |

### View model `Clay`

Underlay sets these properties and fires these triggers. A file may leave any of them out: Underlay only touches the ones it finds,
and its log lists what it found and what was missing or of another type.

| Property | Type | Underlay sets it |
|---|---|---|
| `season` | Enum with the values `spring`, `summer`, `fall`, `winter` (or a Number: 0, 1, 2, 3 in that order) | At start and at midnight, from Settings → Appearance → Seasonal decorations, or from the date. Picks the outfit. |
| `glass` | Boolean | On while Underlay is in Translucent, off in Front. **Required**: see [Translucency](#translucency). |
| `hover` | Boolean | On while the pointer is over him. He doesn't take clicks, so Rive listeners never fire; use this instead. |
| `dozing` | Boolean | On after 5 minutes without a key or the pointer moving; off at the first one. |
| `blink` | Trigger | Every 2.5 to 6.5 seconds, at uneven intervals; 15% of the time twice, 0.32 s apart. Never while dozing. |
| `glasses` | Trigger | An idle: he pushes his glasses back up his nose. |
| `peek` | Trigger | An idle: he ducks below the edge and peeks back out, paws on the edge. Also his hello when Underlay comes back after a minute or more. |
| `stretch` | Trigger | An idle: a big stretch. |
| `yawn` | Trigger | An idle: a yawn, mostly in the evening. |

Use these names exactly: lower case, as written. Older style state machine **inputs** with the same names are not read; put the
properties on the view model and use them as conditions in the state machine.

## The state machine

One layer per thing that can happen at the same time, so that a blink never waits for an idle and the outfit never resets the pose:

| Layer | States | Driven by |
|---|---|---|
| `Body` | `Breathe` (loop) → each idle (one shot) → back to `Breathe`; `Doze` (loop) | Triggers `glasses`, `peek`, `stretch`, `yawn`; `dozing` true → `Doze`, false → a short wake-up, then `Breathe`. Ignore idle triggers while in `Doze`. |
| `Eyes` | `Open` → `Blink` (one shot) → `Open`; `Closed` while dozing; `Happy` while hovered | Trigger `blink`; `dozing`; `hover`. |
| `Outfit` | `Spring`, `Summer`, `Fall`, `Winter` | From **Any State** on `season` equal to each value. Each state is a one-frame animation that shows that outfit's parts and hides the rest. |
| `Glass` | `Solid`, `Glass` | `glass` true → `Glass`, false → `Solid`, each a 0.3 s transition. Keys only the opacity of the groups `Body`, `Face` and `Legs` and of the rims, nothing else. |
| `Look` | `Away`, `AtYou` | `hover`: he turns his head a little toward the viewer, and back. |

- Every one-shot state ends with a transition on **Exit Time 100%** back to its loop. Don't loop an idle.
- Give idle transitions a short **mix** (about 150 ms) so that he never jumps between poses.
- Transitions into an idle should only be allowed from `Breathe`, so that two triggers close together don't cut one off.

## Artboard and export settings

- Artboard `Clay`, **400 × 620**, no fill (transparent), **Clip** on. Underlay fits it inside Clay's spot with the bottom center
  aligned, so the feet must stay on the bottom edge.
- Keep the stretch, a hat and anything that rises within the artboard: the beanie's pom-pom is at about y 100, so there are about 100
  units above it. Peeking means moving below the bottom edge, where Clip hides him.
- **Images: Embedded.** Underlay loads the file on its own, with nothing to fetch referenced or hosted assets, so a referenced image
  draws nothing. This is the most likely reason a file loads with no error and shows nothing.
- No text, so no fonts. No audio.
- Export with **File → Export → Download** (the `.riv` for runtimes), from a current version of the Rive editor. Underlay uses the
  Apple runtime 6.32.
- Keep the file under about 3 MB. The four outfits' parts together are about 2.6 MB as PNG; Rive can compress them on export.

**Size on screen:** Clay is drawn about 84 points high, so one point on screen is about 7.4 units of the artboard. A line or a movement
smaller than 4 units will not show on a Retina display. Blinks, the glasses push and whisker twitches need to be bigger than feels
natural in the editor; preview the artboard at 14% zoom.

## Rig ideas

From `rig/README.txt`, the joints (x, y on the artboard):

- **Front:** body 201, 540 · left arm and sleeve 109, 382 · right arm and sleeve 293, 382 · left leg 150, 480 · right leg 252, 480.
- **Side:** body 190, 540 · near arm 182, 352 · far arm 280, 350 · near leg 175, 475 · far leg 235, 475 · tail 115, 500.

Placing a part from `positions.md`: either keep its origin at 0.5 / 0.5 and put it at X, Y; or set its origin to the listed Origin X/Y
and put it at the pivot. Both land in the same place; the second turns it around its joint.

- **Bones:** a root at the feet (201, 600), a spine bone up to the neck (about 201, 330) and a head bone to the top of the head. The face,
  glasses, hats and sprout follow the head bone; coats, scarves and the body follow the spine. Arms and sleeves share a bone each, at the
  shoulder joints above.
- **Body squash:** bind the body and the coat to the spine with a mesh, or simply scale the body group from the feet, so breathing and
  the stretch don't need bones.
- **Secondary motion:** whiskers, the scarf's tail, the sprout and the pom-pom lag the head by 2 to 4 frames and settle with a small
  overshoot. A **Follow Path** or a rotation that trails the head bone's rotation works well.
- **Glasses:** their own group, constrained to the head, so the `glasses` idle can slide them down 6 to 10 units and push them back.
- **Outfits:** put each outfit's parts in a group named after it (`Spring`, `Summer`, `Fall`, `Winter`, and `Bare` for the plain body
  and arms), and let the `Outfit` layer set their opacity to 0 or 100. Shared parts (face, eyes, glasses, legs) stay outside them.
- **Eyes:** one set at a time: open, closed, happy. A blink is three keys of opacity, or a scale of the open eyes to 10% in y.
- The side view is for later: a turn toward the viewer on hover, or a walk. The front view is the one Underlay needs first.

## Cozy idles

He should feel like a small animal that's comfortable where he is: slow, soft, never startled.

| State | Length | What happens |
|---|---|---|
| `Breathe` | 4 s loop | The body grows 1.5% taller from the feet and back. The head follows 3 frames later. Whiskers drift by 1°. |
| `Blink` | 0.3 s | Close in 0.08 s, hold 0.04 s, open in 0.15 s. |
| `glasses` | 1.4 s | The glasses slip 8 units, he looks at them (eyes down), the near paw comes up and pushes them back with a small overshoot, a satisfied nose twitch. |
| `peek` | 2.6 s | Anticipation (a small rise), then he sinks below the edge in 0.4 s, waits 0.6 s, and his paws (`peek-paw` parts) grip the edge before his head rises to the eyes, looks left and right, and he climbs back up. |
| `stretch` | 3 s | Arms up and out, the body 6% taller, eyes closed, a hold of 0.8 s, then a soft drop with a little bounce. |
| `yawn` | 2.4 s | Head tilts back 6°, the mouth opens (scale the smile in y or swap in an open mouth), eyes closed, then a slow settle and a slow blink. |
| `Doze` | 6 s loop | Eyes closed, head drooped 4° and 6 units lower, breathing slower and deeper (2.5%). A tiny "z" may float up now and then. |
| Wake up | 1 s | A start, a blink, glasses straightened. |

**Easing:** cubic everywhere. Breathing and drifting **ease in-out**, so the loop has no visible seam. Movements that start something
(a rise before the peek, an arm going up) **ease in**; movements that land (glasses pushed home, the stretch released) **ease out** with
a small overshoot, about 5 to 10%, then settle. Nothing linear except fades of under 0.1 s.

**How often:** Underlay decides, so the file doesn't need timers:

| | |
|---|---|
| Blinks | every 2.5 to 6.5 s, now and then a double one |
| Idles | every 35 to 90 s, never the same twice in a row |
| How often each idle comes | glasses 4, peek 2, stretch 2, yawn 0.5 (3 from 9 pm to 6 am) |
| Cooldowns | stretch at most every 10 minutes, yawn every 5 |
| Not while | dozing, or with the pointer on him |
| Dozing | after 5 minutes without input |
| Hello | `peek` when he comes back into view after a minute or more |

Underlay draws him at 30 frames a second; animate at 60 if you like, it is resampled.

## Translucency

In Translucent, Underlay is a see-through layer over the desktop, and Clay turns to glass with it. In Front he is solid. Underlay tells
the file which with `glass`.

**Every animation must work in glass.** Breathing, blinks, each idle, dozing, waking and looking at the pointer play the same in
Translucent as in Front, only see-through. A file without `glass` doesn't pass: Underlay plays it in Front only, and in Translucent shows
its own still glass picture, so he stops moving there.

How to build it so that this comes for free:

- **Glass is its own layer.** The `Glass` layer keys only the opacity of three groups and of the rims. The other layers never key those,
  and the `Glass` layer never keys a part or a bone. Then nothing an idle does can undo glass, and glass can't stop an idle.
  | Group or part | Solid | Glass |
  |---|---|---|
  | `Body` (body, coats, scarves, arms, sleeves, paws, hats, sprout, tail) | 100% | 20 to 25% |
  | `Legs` | 100% | 20 to 25% |
  | `Face` (eyes, nose, mouth, whiskers, glasses) | 100% | 50 to 55% |
  | Every rim | 0% | 100% |

  Rive can't blur what's behind him, but whatever is partly transparent lets the desktop show through, and his own colors at a fifth of
  their strength become the glass's faint tint.
- **A rim on every moving part.** `rive-kit/glass/front` and `rive-kit/glass/side` have `<part>-rim.png` for each part of his outline,
  bright where it faces the light at the upper left. Import each at the same X and Y as its part (it is the same size), in the **same
  group or bone**, just in front of it. Then the rim follows the arm in the stretch, the paws in the peek and the head in the yawn. The
  face parts have no rims: at half strength they read by themselves.
- **One sheen.** A soft white diagonal band, about 20% at its brightest, from upper right to lower left, on the spine bone, clipped to
  the body. Or use `rim-<season>.png` on the spine bone in place of the body's rims, if he moves little.
- **Don't switch animations for glass.** No `Breathe glass` or `Stretch glass`: the same states play, and only the `Glass` layer differs.
- The 0.3 s fade between `Solid` and `Glass` is the transition's duration; never show both at full strength.

`rive-kit/glass/glass-<season>.png` shows the look to aim for, as Underlay draws him without a file.

## Trying a file in Underlay

1. In Underlay, Settings → Appearance, click **Show in Finder** next to Clay's folder (it is
   `~/Library/Application Support/Underlay/Clay`). **Play animations from Clay's folder** above it is on by default. Links and files over
   20 MB are refused.
2. Save or copy your export there as `clay.riv`. Underlay plays it within a second, without a restart, and goes back to its own
   when you remove it. Saving a new version replaces it at once.
3. Read what Underlay found, in Terminal:

   ```sh
   /usr/bin/log stream --level debug --predicate 'subsystem == "local.underlay.Underlay" AND category == "clay"'
   ```

   (`/usr/bin/log` in full: a shell setting can hide the plain `log` command.) Each load says which artboard, state machine and view
   model it used, and which properties it found or missed. Rive's own errors appear here too, and a line says why a file that loaded
   isn't playing: Translucent without `glass`, Reduce Motion, Low Power Mode or a sleeping display. Console.app shows the same with
   the filter `category:clay`.

To ship it inside the app, put it at `Assets/Clay/rive/clay.riv` and build with `scripts/build-app.sh`.

## A rough idle

`rive-kit/rough-idle-winter.riv` (removed with the kit; in git history) was written by a script (`scripts/clay-rough-idle.py`, removed too), not in the Rive editor, to check the pipeline
end to end. It has the artboard `Clay` with Clay's winter parts placed from `positions.json`, and the state machine `Clay` with three
layers: `Body` plays `Breathe` (4 s, 1.5% from the feet, the face 10 frames behind), `Eyes` plays `Blink` (one every 5 s), and `Glass`
fades in 0.3 s between `Solid` and `Glass` on the view model `Clay`'s boolean `glass`, keying only the groups `Body`, `Face`, `Legs`
and one whole-body rim, as above. It ignores the season, hover, dozing and the idle triggers.

Tested 2026-12-15 in Underlay: it loads, draws the parts in the right order and place, and breathes and blinks both solid and in glass
(measured on screen). Use it to see the size and speed on screen; the real file should be made in Rive from the kit, with the whole view
model above.

## Test checklist

- [ ] The log says `Artboard Clay; state machine Clay; view model Clay with season, glass, dozing, hover, blink, glasses, peek, stretch, yawn`, with nothing missing.
- [ ] Each season (Settings → Appearance → Seasonal decorations: Spring, Summer, Fall, Winter) shows the right outfit and no part of another, from the first frame.
- [ ] Changing the season while an idle plays doesn't reset or skip it.
- [ ] The feet touch the bottom edge of the window in every pose, and nothing is cut off at the top during the stretch.
- [ ] Translucent: he is glass and the desktop shows through; Front: he is solid. Switching back and forth with ⌥⌘K fades and never shows both.
- [ ] **In Translucent, every animation plays:** breathing, blinks (single and double), each idle (glasses, peek, stretch, yawn), dozing and waking, and looking at the pointer, with the rims following every moving part. Fire the idles from the state machine panel in Rive to check each in the `Glass` state too.
- [ ] The log doesn't say "isn't playing" in Translucent.
- [ ] Blinks are visible at the real size, and a double blink reads as two.
- [ ] Each idle starts and ends in the `Breathe` pose without a jump, also when a blink comes in the middle.
- [ ] Two idle triggers close together don't cut the first off.
- [ ] Pointer over him: he looks at you; away: he looks back. No idle starts while the pointer is on him.
- [ ] Leave the Mac alone for 5 minutes: he dozes off; touch a key: he wakes up and breathes normally.
- [ ] Hide Underlay for more than a minute and bring it back: he peeks hello.
- [ ] With Reduce Motion on (System Settings → Accessibility → Display) or in Low Power Mode he stands still as his picture.
- [ ] Light and dark appearance, over a bright and a dark wallpaper: his outline reads in all four.
- [ ] Activity Monitor: Underlay stays under about 3% CPU while he breathes, and close to 0 while he is hidden.
- [ ] The file is under about 3 MB, with every image embedded.
