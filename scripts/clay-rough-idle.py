#!/usr/bin/env -S python3 -I
# Run from the repository: python3 -I scripts/clay-rough-idle.py Assets/Clay/rive-kit Assets/Clay/rive-kit/rough-idle-winter.riv
"""Writes a rough Clay idle as a .riv: winter outfit, breathing and blinking, with an artboard and state machine named Clay.
No view model: it reacts to nothing Underlay sets. Usage: make_clay_riv.py KIT_DIR OUT.riv"""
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

stream = bytearray(b"RIVE" + varuint(7) + varuint(0) + varuint(0) + varuint(0))  # version 7.0, file id 0, no extra property types
stream += Obj(23).end()  # Backboard
for i, p in enumerate(chosen):
    stream += Obj(105).s(203, p["file"].split("/")[1]).u(204, i).f(208, p["width"]).f(207, p["height"]).end()  # ImageAsset
    stream += Obj(106).raw(212, open(f"{kit}/{p['file']}", "rb").read()).end()  # FileAssetContents, embedded

FEET_X, FEET_Y = 201.0, 600.0
stream += Obj(1).s(4, "Clay").f(7, 400).f(8, 620).b(196, True).f(11, 0).f(12, 0).end()       # Artboard, index 0
stream += Obj(2).s(4, "Breath").u(5, 0).f(13, FEET_X).f(14, FEET_Y).end()                     # Node, index 1
stream += Obj(2).s(4, "Face").u(5, 1).f(13, 0).f(14, 0).end()                                 # Node, index 2
index = {}
for i, p in enumerate(chosen):
    name = p["file"].split("/")[1][:-4]
    if name in LEGS: parent, x, y = 0, p["x"], p["y"]
    else: parent, x, y = (2 if name in FACE else 1), p["x"] - FEET_X, p["y"] - FEET_Y
    o = Obj(100).s(4, name).u(5, parent).u(206, i).f(13, x).f(14, y)
    if name == "16-eyes-closed": o.f(18, 0)
    stream += o.end()
    index[name] = 3 + i

def keyed(obj, prop, frames, interpolation=1):
    out = Obj(25).u(51, obj).end() + Obj(26).u(53, prop).end()
    for frame, value in frames: out += Obj(30).u(67, frame).f(70, value).u(68, interpolation).end()
    return out

# Breathe: 4 s, eased by many linear keys along a cosine.
fps, length = 60, 240
breath = [(f, 1 + 0.0075 * (1 - math.cos(2 * math.pi * f / length))) for f in range(0, length + 1, 8)]
squash = [(f, 1 - 0.0035 * (1 - math.cos(2 * math.pi * f / length))) for f in range(0, length + 1, 8)]
# The face follows a little later, and settles a touch lower.
face = [(f, 1.2 * (1 - math.cos(2 * math.pi * (f - 10) / length)) - 1.2) for f in range(0, length + 1, 8)]
stream += Obj(31).s(55, "Breathe").u(56, fps).u(57, length).u(59, 1).end()
stream += keyed(1, 17, breath) + keyed(1, 16, squash) + keyed(2, 14, face)
# Blink: once every 5 s, sometimes it's enough to look alive.
blink = 300
stream += Obj(31).s(55, "Blink").u(56, fps).u(57, blink).u(59, 1).end()
stream += keyed(index["15-eyes-open"], 18, [(0, 1), (200, 0), (209, 1)], 0)
stream += keyed(index["16-eyes-closed"], 18, [(0, 0), (200, 1), (209, 0)], 0)

stream += Obj(53).s(55, "Clay").end()  # StateMachine
for layer, animation in [("Body", 0), ("Eyes", 1)]:
    stream += Obj(57).s(138, layer).end()          # StateMachineLayer
    stream += Obj(63).end()                        # EntryState, state 0
    stream += Obj(65).u(151, 3).end()              #   -> state 3
    stream += Obj(62).end()                        # AnyState, 1
    stream += Obj(64).end()                        # ExitState, 2
    stream += Obj(61).u(149, animation).end()      # AnimationState, 3
open(out, "wb").write(stream)
print(f"{out}: {len(stream)} bytes, {len(chosen)} parts")
