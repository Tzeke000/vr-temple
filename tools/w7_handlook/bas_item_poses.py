#!/usr/bin/env python3
"""(7A W7, w7_handlook_1116) PER-ITEM HAND POSES learned from Blade & Sorcery's HandPoseData — append-only into data/hand_poses.json.

Learn + rewrite: B&S's joint angles are on THEIR rig; ours are fractions of OUR rig's max bend (70 / 95 / 65 deg). So we take only the
DIFFERENCE B&S authors between an item class's pose and its HandleDefault (deg, per finger, per joint) and add it onto OUR tuned base
pose ("handle", or "pistol" for the musket stock): a dagger hilt closes the DIPs ~8 deg more than a sword hilt (HandleSmall), a fat
mace/cannon handle opens every joint 2-8 deg (HandleLarge), a bow riser rolls the knuckles in (HandleBow), a straight musket wrist opens
middle/ring/little (HandleMusket). The delta is scaled by each key's input / the last key's input, so the open pre-shape stays ours and
the SURFACE (last key) gets the whole difference. Clamped to [0, 1].

Source numbers: /data/re_work/bas/json_1113/HandPoses/HandPose_<name>.json, HumanMale rightFingers, joint angle = 2*acos(|q.w|) of each
phalanx's localRotation (extractor: /data/re_work/scripts/w7hl_1116/poses.py). HandleArrow == HandleBowString joint-for-joint ⇒ an arrow
held by the shaft uses our existing "nock" pose (g7a's HandleBowString port) — no new pose.

  python3 -I tools/w7_handlook/bas_item_poses.py data/hand_poses.json   # idempotent: rewrites only the generated poses
"""
import json, re, sys

MAXDEG = (70.0, 95.0, 65.0)
FINGERS = ("thumb", "index", "middle", "ring", "little")
# B&S HumanMale right hand: [proximal, intermediate, distal] degrees
BAS = {
    "HandleDefault": {"thumb": [94.5, 12.3, 63.0], "index": [54.6, 81.0, 45.4], "middle": [71.5, 77.5, 49.8], "ring": [81.5, 70.0, 44.8], "little": [94.0, 47.7, 50.1]},
    "HandleSmall":   {"thumb": [94.5, 12.3, 63.0], "index": [60.8, 81.0, 53.3], "middle": [71.4, 79.7, 58.0], "ring": [81.5, 68.4, 53.2], "little": [94.2, 51.2, 55.7]},
    "HandleLarge":   {"thumb": [95.4, 12.3, 67.1], "index": [50.3, 79.3, 45.4], "middle": [65.1, 73.3, 47.3], "ring": [75.4, 68.9, 39.5], "little": [87.8, 39.9, 43.5]},
    "HandleBow":     {"thumb": [114.5, 33.4, 63.0], "index": [81.0, 81.0, 37.0], "middle": [87.6, 71.5, 43.1], "ring": [89.2, 61.5, 41.0], "little": [94.4, 19.4, 56.2]},
    "HandleMusket":  {"thumb": [94.5, 12.3, 63.0], "index": [12.3, 2.5, 45.4], "middle": [59.2, 59.4, 49.8], "ring": [69.1, 51.8, 44.8], "little": [56.7, 47.7, 50.1]},
}
# name: (B&S pose, our base pose, fingers that take the delta, why)
GEN = {
    "handle_small": ("HandleSmall", "handle", FINGERS,
        "(7A W7, B&S HandleSmall - HandleDefault) a DAGGER / knife hilt (~1.2 cm radius): the 'handle' fist with the finger tips closed ~8 deg more (DIPs) - a thin hilt is wrapped tighter."),
    "handle_large": ("HandleLarge", "handle", FINGERS,
        "(7A W7, B&S HandleLarge - HandleDefault) a FAT handle (mace grip, cannon handles, ~2.2 cm radius): every joint 2-8 deg more open than 'handle', the little finger most."),
    "bow_riser": ("HandleBow", "handle", FINGERS,
        "(7A W7, B&S HandleBow - HandleDefault) the BOW RISER: knuckles rolled in (index MCP +26 deg, middle +16), PIPs opened, little finger's middle joint open 28 deg, thumb wrapped over (+20/+21 deg) - a push grip, not a sword fist."),
    "musket": ("HandleMusket", "pistol", ("thumb", "middle", "ring", "little"),
        "(7A W7, B&S HandleMusket - HandleDefault on our 'pistol') a STRAIGHT stock wrist (the Mosin bolt sniper): middle/ring opened ~12-18 deg, the little finger's knuckle 37 deg open (it lies under the wrist, not round a pistol grip); the index stays OUR trigger finger."),
}

def gen_pose(poses, name):
    src, base, fingers, why = GEN[name]
    b = poses[base]
    out = {"_why": why}
    for f in FINGERS:
        fd = json.loads(json.dumps(b[f]))
        if f in fingers:
            d = [(BAS[src][f][j] - BAS["HandleDefault"][f][j]) / MAXDEG[j] for j in range(3)]
            last = float(fd["keys"][-1][0]) or 1.0
            for k in fd["keys"]:
                w = float(k[0]) / last
                k[1] = [round(min(1.0, max(0.0, k[1][j] + d[j] * w)), 3) for j in range(3)]
            # (rg7a-1116, hold_poses_unit S2) GUARD: closing never OPENS a joint — a B&S delta can take the surface below the base's
            # open key (musket little MCP 0.45 -> 0.367: the knuckle opened as the hand closed). Earlier keys are capped by later ones.
            ks = fd["keys"]
            for i in range(len(ks) - 2, -1, -1):
                ks[i][1] = [min(ks[i][1][j], ks[i + 1][1][j]) for j in range(3)]
            assert all(ks[i][1][j] <= ks[i + 1][1][j] for i in range(len(ks) - 1) for j in range(3)), (name, f, "not monotone")
        out[f] = fd
    return out

def fmt(name, p):
    lines = ['    "%s": {' % name, '      "_why": %s,' % json.dumps(p["_why"])]
    for i, f in enumerate(FINGERS):
        lines.append('      %-9s %s%s' % ('"%s":' % f, json.dumps(p[f]), "," if i < 4 else ""))
    lines.append("    }")
    return "\n".join(lines)

def main(path):
    txt = open(path).read()
    data = json.loads(txt)
    for name in GEN:                                        # idempotent: drop our old copies (text + id) first
        txt = re.sub(r',\n    "%s": \{.*?\n    \}' % name, "", txt, flags=re.S)
    data = json.loads(txt)
    ids = data["ids"]
    for name in GEN:
        if name not in ids: ids.append(name)
    txt = re.sub(r'"ids": \[[^\]]*\]', '"ids": ' + json.dumps(ids), txt, count=1)
    block = ",\n".join(fmt(n, gen_pose(data["poses"], n)) for n in GEN)
    end = "\n    }\n  }\n}"                                   # the last pose's close, "poses" close, file close
    k = txt.rstrip().rfind(end)
    assert k > 0, "hand_poses.json layout changed - can't find the end of poses"
    txt = txt[:k] + "\n    },\n" + block + "\n  }\n}\n"
    json.loads(txt)                                         # must parse (rule 7)
    open(path, "w").write(txt)
    print("ok:", ", ".join(GEN), "ids", len(ids))

if __name__ == "__main__":
    main(sys.argv[1])
