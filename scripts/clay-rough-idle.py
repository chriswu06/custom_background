#!/usr/bin/env -S python3 -I
# Run from the repository: scripts/clay-rough-idle.py Assets/Clay/rive-kit Assets/Clay/rive-kit/rough-idle-winter.riv
"""Writes a rough Clay idle as a .riv, without the Rive editor: winter outfit, breathing and blinking, solid or glass.

- Artboard `Clay` (400 x 620), state machine `Clay`, view model `Clay` with one boolean, `glass`, and a default instance.
- Layers: `Body` plays `Breathe` (4 s loop), `Eyes` plays `Blink` (one every 5 s), `Glass` fades between `Solid` and `Glass`
  in 0.3 s when `glass` changes. Breathing and blinking are on their own layers, so they go on in glass.
- Glass: the body and legs at 22%, the face at 55% (his own colors become the glass's faint tint), and rim-winter.png, the
  edge and sheen of the glass Clay, over him.

The layout of the view model, its instance and the bound transition conditions follows the runtime's own test file
tests/unit_tests/assets/early_exit_reversal.riv. Usage: clay-rough-idle.py KIT_DIR OUT.riv"""
import json, math, struct, sys

kit, out = sys.argv[1], sys.argv[2]
parts = json.load(open(f"{kit}/positions.json"))["front"]
WINTER = {"04-winter-scarf-back", "08-body-for-winter-coat", "09-leg-left", "10-leg-right", "11-whiskers-left", "12-whiskers-right",
          "13-mouth-smile", "14-nose", "15-eyes-open", "16-eyes-closed", "18-glasses", "21-winter-coat", "23-paw-left-for-sleeve",
          "25-paw-right-for-sleeve", "27-fall-winter-sleeve-left", "29-fall-winter-sleeve-right", "30-winter-scarf-tail",
          "31-winter-scarf", "35-winter-beanie"}
FACE = {"11-whiskers-left", "12-whiskers-right", "13-mouth-smile", "14-nose", "15-eyes-open", "16-eyes-closed", "18-glasses", "35-winter-beanie"}
LEGS = {"09-leg-left", "10-leg-right"}
chosen = [p for p in parts if p["file"].split("/")[1][:-4] in WINTER]
chosen.sort(key=lambda p: p["file"], reverse=True)  # front-most first: the runtime draws the first one last
RIM = {"file": "glass/rim-winter.png", "width": 400, "height": 620, "x": 200.0, "y": 310.0}

def varuint(n):
    b = bytearray()
    while True:
        byte = n & 0x7F; n >>= 7
        if n: b.append(byte | 0x80)
        else: b.append(byte); return bytes(b)

class Obj:
    def __init__(self, type_key): self.data = bytearray(varuint(type_key))
    def u(self, key, v): self.data += varuint(key) + varuint(v); return self
    def f(self, key, v): self.data += varuint(key) + struct.pack("<f", v); return self
    def s(self, key, v): e = v.encode(); self.data += varuint(key) + varuint(len(e)) + e; return self
    def b(self, key, v): self.data += varuint(key) + (b"\x01" if v else b"\x00"); return self
    def raw(self, key, v): self.data += varuint(key) + varuint(len(v)) + v; return self
    def end(self): return bytes(self.data + varuint(0))

stream = bytearray(b"RIVE" + varuint(7) + varuint(3) + varuint(0) + varuint(0))  # version 7.3, file id 0, no extra property types
stream += Obj(23).end()  # Backboard
images = [RIM] + chosen
for i, p in enumerate(images):
    stream += Obj(105).s(203, p["file"].split("/")[1]).u(204, i).f(208, p["width"]).f(207, p["height"]).end()  # ImageAsset
    stream += Obj(106).raw(212, open(f"{kit}/{p['file']}", "rb").read()).end()  # FileAssetContents, embedded

# View model Clay { glass: Boolean }, and its default instance.
stream += Obj(435).s(557, "Clay").end()                       # ViewModel 0
stream += Obj(448).s(557, "glass").end()                      #   ViewModelPropertyBoolean 0
stream += Obj(437).u(566, 0).s(4, "Default").end()            # ViewModelInstance of view model 0
stream += Obj(449).u(554, 0).end()                            #   ViewModelInstanceBoolean, property 0, false

FEET_X, FEET_Y = 201.0, 600.0
stream += Obj(1).s(4, "Clay").f(7, 400).f(8, 620).b(196, True).f(11, 0).f(12, 0).u(236, 0).u(583, 0).end()  # Artboard, 0
stream += Obj(2).s(4, "Breath").u(5, 0).f(13, FEET_X).f(14, FEET_Y).end()     # Node 1: breathes from the feet
stream += Obj(2).s(4, "Face").u(5, 1).f(13, 0).f(14, 0).end()                 # Node 2
stream += Obj(2).s(4, "Body").u(5, 1).f(13, 0).f(14, 0).end()                 # Node 3
stream += Obj(2).s(4, "Legs").u(5, 0).f(13, 0).f(14, 0).end()                 # Node 4: the legs don't breathe
stream += Obj(100).s(4, "Rim").u(5, 1).u(206, 0).f(13, RIM["x"] - FEET_X).f(14, RIM["y"] - FEET_Y).f(18, 0).end()  # 5, on top
index = {}
for i, p in enumerate(chosen):
    name = p["file"].split("/")[1][:-4]
    if name in LEGS: parent, x, y = 4, p["x"], p["y"]
    else: parent, x, y = (2 if name in FACE else 3), p["x"] - FEET_X, p["y"] - FEET_Y
    o = Obj(100).s(4, name).u(5, parent).u(206, i + 1).f(13, x).f(14, y)
    if name == "16-eyes-closed": o.f(18, 0)
    stream += o.end()
    index[name] = 6 + i

def keyed(obj, prop, frames, interpolation=1):
    out = Obj(25).u(51, obj).end() + Obj(26).u(53, prop).end()
    for frame, value in frames: out += Obj(30).u(67, frame).f(70, value).u(68, interpolation).end()
    return out

OPACITY, SCALE_X, SCALE_Y, Y = 18, 16, 17, 14
# 0 Breathe: 4 s, eased by many linear keys along a cosine.
fps, length = 60, 240
breath = [(f, 1 + 0.0075 * (1 - math.cos(2 * math.pi * f / length))) for f in range(0, length + 1, 8)]
squash = [(f, 1 - 0.0035 * (1 - math.cos(2 * math.pi * f / length))) for f in range(0, length + 1, 8)]
face = [(f, 1.2 * (1 - math.cos(2 * math.pi * (f - 10) / length)) - 1.2) for f in range(0, length + 1, 8)]  # 10 frames behind
stream += Obj(31).s(55, "Breathe").u(56, fps).u(57, length).u(59, 1).end()
stream += keyed(1, SCALE_Y, breath) + keyed(1, SCALE_X, squash) + keyed(2, Y, face)
# 1 Blink: once every 5 s.
stream += Obj(31).s(55, "Blink").u(56, fps).u(57, 300).u(59, 1).end()
stream += keyed(index["15-eyes-open"], OPACITY, [(0, 1), (200, 0), (209, 1)], 0)
stream += keyed(index["16-eyes-closed"], OPACITY, [(0, 0), (200, 1), (209, 0)], 0)
# 2 Solid and 3 Glass: one frame each; the transition between them fades.
for name, body, face_, rim in [("Solid", 1, 1, 0), ("Glass", 0.22, 0.55, 1)]:
    stream += Obj(31).s(55, name).u(56, fps).u(57, 1).end()
    stream += keyed(3, OPACITY, [(0, body)]) + keyed(4, OPACITY, [(0, body)]) + keyed(2, OPACITY, [(0, face_)]) + keyed(5, OPACITY, [(0, rim)])

def when_glass(to_state, value):
    """A transition of 0.3 s, taken when the view model's `glass` equals `value`."""
    out = Obj(65).u(151, to_state).u(152, 32).u(158, 300).end()     # StateTransition, duration in ms
    out += Obj(482).end()                                           # TransitionViewModelCondition
    out += Obj(472).end()                                           #   BindablePropertyBoolean
    out += Obj(447).raw(588, varuint(0) + varuint(0)).u(586, 634).end()  # DataBindContext: view model 0, property 0
    out += Obj(479).end()                                           #   TransitionPropertyViewModelComparator
    out += (Obj(481).u(647, 1) if value else Obj(481)).end()        #   TransitionValueBooleanComparator
    return out

stream += Obj(53).s(55, "Clay").end()  # StateMachine
for layer, animation in [("Body", 0), ("Eyes", 1)]:
    stream += Obj(57).s(138, layer).end()          # StateMachineLayer
    stream += Obj(63).end()                        # EntryState, state 0
    stream += Obj(65).u(151, 3).end()              #   -> state 3
    stream += Obj(62).end()                        # AnyState, 1
    stream += Obj(64).end()                        # ExitState, 2
    stream += Obj(61).u(149, animation).end()      # AnimationState, 3
stream += Obj(57).s(138, "Glass").end()
stream += Obj(63).end() + Obj(65).u(151, 3).end()  # Entry, 0 -> Solid
stream += Obj(62).end() + Obj(64).end()            # Any 1, Exit 2
stream += Obj(61).u(149, 2).end() + when_glass(4, True)   # Solid, 3 -> Glass when glass is true
stream += Obj(61).u(149, 3).end() + when_glass(3, False)  # Glass, 4 -> Solid when glass is false
open(out, "wb").write(stream)
print(f"{out}: {len(stream)} bytes, {len(chosen)} parts and the rim")
