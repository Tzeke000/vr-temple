# gn7a-1116 (list 7A): the new guns' points in THEIR cut frame (origin = the trigger hand's grip, muzzle −Z, metres) — read off the
# gridded cut stills (tools/gn7a_guns/look_cut.py) and the cut report (run_cut.sh PART/MAGCENTRE lines). ONE source for:
#   python3 spec.py overlay KIND STILL_PREFIX   → the points drawn on the side/top stills (checking)
#   python3 spec.py gd KIND                      → the firearm.gd LAYOUT entry (pasted into scripts/firearm.gd)
import sys, json
V = lambda x, y, z: (x, y, z)
SPEC = {
 "desert_eagle": {"muzzle": V(0, 0.083, -0.210), "rear": V(0, 0.100, 0.008), "port": V(0.02, 0.09, -0.05), "slide": V(0, 0.085, 0.015), "com": V(0, 0.05, -0.05),
   "grips": [{"at": V(0, 0, 0), "axis": V(0, 0.95, -0.31), "reach": 0.08, "pose": "pistol"}, {"at": V(0, 0.085, 0.015), "reach": 0.06, "slide": True},
             {"at": V(0, 0.005, -0.055), "reach": 0.07, "second_only": True}],
   "mag_seat": V(0.0, 0.0094, -0.0059), "mag_top": 0.0635, "mag_kind": "deagle_8", "part": "Slide", "round": "",
   "prims": [(V(0.034, 0.07, 0.28), V(0, 0.069, -0.075)), (V(0.038, 0.10, 0.06), V(0, 0.005, 0.01)), (V(0.02, 0.03, 0.05), V(0, 0.03, -0.05))]},
 "ak47": {"muzzle": V(0, 0.086, -0.610), "rear": V(0, 0.134, -0.227), "port": V(0.02, 0.10, -0.17), "slide": V(0.026, 0.098, -0.215), "com": V(0, 0.05, -0.2),
   "grips": [{"at": V(0, 0, 0), "axis": V(0, 0.9, -0.43), "reach": 0.09, "pose": "pistol"}, {"at": V(0.026, 0.098, -0.215), "reach": 0.05, "slide": True},
             {"at": V(0, 0.065, -0.357), "reach": 0.14, "support": True, "pose": "rifle_fore"}],
   "mag_seat": V(-0.0045, -0.0224, -0.1825), "mag_top": 0.0993, "mag_kind": "ak_30", "part": "Bolt", "round": "", "stock": V(0, 0.068, 0.243),
   "prims": [(V(0.05, 0.10, 0.56), V(0, 0.088, -0.337)), (V(0.045, 0.11, 0.33), V(0, 0.053, 0.108)), (V(0.03, 0.10, 0.05), V(0, -0.007, 0.003))]},
 "mp5": {"muzzle": V(0, 0.194, -0.437), "rear": V(0, 0.177, 0.02), "port": V(0.02, 0.198, -0.135), "slide": V(-0.025, 0.185, -0.315), "com": V(0, 0.12, -0.12),
   "grips": [{"at": V(0, 0, 0), "axis": V(0, 0.88, -0.47), "reach": 0.09, "pose": "pistol"}, {"at": V(-0.025, 0.185, -0.315), "reach": 0.05, "slide": True},
             {"at": V(0, 0.115, -0.29), "reach": 0.12, "support": True, "pose": "rifle_fore"}],
   "mag_seat": V(0.0, 0.0125, -0.2284), "mag_top": 0.093, "mag_kind": "mp5_30", "part": "Bolt", "round": "", "stock": V(0, 0.082, 0.235),
   "prims": [(V(0.05, 0.11, 0.54), V(0, 0.155, -0.175)), (V(0.03, 0.11, 0.06), V(0, -0.01, -0.005)), (V(0.05, 0.15, 0.16), V(0, 0.04, 0.175))]},
 "revolver": {"muzzle": V(0.0005, 0.0685, -0.256), "rear": V(0.0005, 0.083, -0.06), "port": V(-0.032, 0.0495, -0.07), "slide": V(-0.018, 0.0565, -0.088), "com": V(0, 0.04, -0.08),
   "grips": [{"at": V(0, 0, 0), "axis": V(0, 0.86, -0.51), "reach": 0.08, "pose": "pistol"}, {"at": V(-0.018, 0.0565, -0.088), "reach": 0.05, "slide": True}],
   "load_port": V(-0.032, 0.0495, -0.064), "part": "Cylinder", "round": "brass38",
   "cyl": {"axis": (0.0, 0.0565), "pivot": (-0.0125, 0.037), "r": 0.012, "bore_deg": 90.0, "z": -0.088},
   "prims": [(V(0.03, 0.09, 0.06), V(0, 0.0, 0.0)), (V(0.038, 0.05, 0.12), V(0, 0.055, -0.06)), (V(0.016, 0.035, 0.15), V(0.0005, 0.07, -0.18))]},
 "pulse_pistol": {"muzzle": V(0, 0.115, -0.243), "rear": V(0, 0.12, 0.0), "port": V(0, 0.1, -0.1), "slide": V(0, 0, 0), "com": V(0, 0.06, -0.08),
   "grips": [{"at": V(0, 0, 0), "axis": V(0, 0.885, -0.465), "reach": 0.08, "pose": "pistol"}, {"at": V(0, -0.003, -0.111), "reach": 0.07, "second_only": True}],
   "energy": True, "part": "", "round": "", "readout": V(0, 0.112, 0.0), "beam": (0.4, 1.0, 0.5),
   "prims": [(V(0.05, 0.10, 0.29), V(0, 0.095, -0.1)), (V(0.03, 0.08, 0.05), V(0, -0.005, 0.0)), (V(0.03, 0.08, 0.04), V(0, -0.005, -0.11))]},
 "heavy_cannon": {"muzzle": V(0, 0.21, -0.59), "rear": V(0, 0.36, 0.0), "port": V(0, 0.2, -0.3), "slide": V(0, 0, 0), "com": V(0, 0.15, -0.15),
   "grips": [{"at": V(0, 0, 0), "axis": V(0, 0.9, -0.43), "reach": 0.09, "pose": "pistol"},
             {"at": V(0, 0.02, -0.34), "axis": V(0, 0.97, -0.22), "reach": 0.12, "support": True, "pose": "rifle_fore"}],
   "energy": True, "part": "", "round": "", "readout": V(0, 0.345, 0.05), "beam": (1.0, 0.45, 0.15), "stock": V(0, 0.19, 0.34),
   "prims": [(V(0.13, 0.34, 0.95), V(0, 0.24, -0.125)), (V(0.035, 0.11, 0.05), V(0, -0.02, 0.0)), (V(0.035, 0.11, 0.04), V(0, 0.0, -0.34))]},
}

SPEC.update({
 "henry_lever": {"muzzle": V(0, 0.0435, -0.722), "rear": V(0, 0.065, -0.255), "port": V(0, 0.05, -0.17), "slide": V(0, -0.045, -0.06), "com": V(0, 0.0, -0.2),
   "grips": [{"at": V(0, 0, 0), "axis": V(0, 0.8, -0.6), "reach": 0.09, "pose": "pistol"}, {"at": V(0, -0.045, -0.06), "reach": 0.05, "slide": True},
             {"at": V(0, 0.025, -0.325), "reach": 0.14, "support": True, "pose": "rifle_fore"}],
   "load_port": V(0.016, 0.015, -0.195), "load_into": V(-0.45, 0.0, -0.89), "part": "Lever", "round": "brass38", "stock": V(0, -0.04, 0.245),
   "lever": {"pivot": V(0, 0.005, -0.16), "deg": 50.0, "dir": V(0, -0.62, -0.78)},
   "prims": [(V(0.035, 0.075, 0.64), V(0, 0.0225, -0.405)), (V(0.045, 0.15, 0.35), V(0, -0.051, 0.09))]},
 "double_barrel": {"muzzle": V(0, 0.04, -0.787), "rear": V(0, 0.07, -0.13), "port": V(0, 0.07, -0.14), "slide": V(0, 0.06, -0.2), "com": V(0, 0.02, -0.15),
   "grips": [{"at": V(0, 0, 0), "axis": V(0, 0.8, -0.6), "reach": 0.09, "pose": "pistol"}, {"at": V(0, 0.06, -0.2), "reach": 0.05, "slide": True},
             {"at": V(0, 0.015, -0.30), "reach": 0.14, "support": True, "pose": "rifle_fore"}],
   "load_port": V(0, 0.065, -0.14), "load_into": V(0, -0.5, -0.866), "part": "Barrels", "round": "shell", "stock": V(0, -0.03, 0.33),
   "brk": {"hinge": V(0, 0.005, -0.18), "deg": 30.0, "chambers": [V(-0.0145, 0.04, -0.155), V(0.0145, 0.04, -0.155)]},
   "prims": [(V(0.045, 0.16, 0.35), V(0, -0.05, 0.175)), (V(0.06, 0.10, 0.2), V(0, 0.02, -0.1)), (V(0.06, 0.04, 0.6), V(0, 0.035, -0.45))]},
 "grenade_launcher": {"muzzle": V(0, 0.13, -0.339), "rear": V(0, 0.20, -0.16), "port": V(-0.07, 0.13, -0.005), "slide": V(-0.035, 0.13, -0.2), "com": V(0, 0.07, -0.1),
   "grips": [{"at": V(0, 0, 0), "axis": V(0, 0.81, -0.59), "reach": 0.09, "pose": "pistol"}, {"at": V(-0.035, 0.13, -0.2), "reach": 0.06, "slide": True},
             {"at": V(0, -0.018, -0.222), "axis": V(0, 0.99, -0.1), "reach": 0.12, "support": True, "pose": "rifle_fore"}],
   "load_port": V(-0.07, 0.13, -0.005), "part": "Barrel", "round": "grenade40", "stock": V(0, 0.073, 0.324),
   "cyl": {"axis": (0.0, 0.13), "pivot": (-0.035, 0.095), "r": 0.0, "bore_deg": 90.0, "z": -0.063}, "cyl_swing": 90.0,
   "prims": [(V(0.075, 0.09, 0.37), V(0, 0.125, -0.155)), (V(0.04, 0.12, 0.30), V(0, 0.06, 0.18)), (V(0.03, 0.09, 0.05), V(0, 0.0, 0.0)), (V(0.035, 0.09, 0.04), V(0, -0.02, -0.222))]},
})

def overlay(kind, pre):
    from PIL import Image, ImageDraw
    S = SPEC[kind]; meta = json.load(open(pre + ".json")); span = meta["span"]; c = meta["c"]
    pts = [("muz", S["muzzle"], (255, 60, 60)), ("rear", S["rear"], (255, 200, 0)), ("port", S["port"], (255, 120, 255))]
    for i, g in enumerate(S["grips"]): pts.append(("g%d%s" % (i, "S" if g.get("slide") else ("F" if g.get("support") else "")), g["at"], (60, 255, 60)))
    if "mag_seat" in S: pts.append(("mag", S["mag_seat"], (60, 200, 255)))
    if "stock" in S: pts.append(("stk", S["stock"], (200, 200, 200)))
    if "load_port" in S: pts.append(("load", S["load_port"], (255, 255, 255)))
    if "readout" in S: pts.append(("rd", S["readout"], (0, 255, 255)))
    if "lever" in S: pts.append(("piv", S["lever"]["pivot"], (255, 0, 0)))
    if "brk" in S:
        pts.append(("hng", S["brk"]["hinge"], (255, 0, 0)))
        for i, ch in enumerate(S["brk"]["chambers"]): pts.append(("ch%d" % i, ch, (255, 255, 0)))
    for v in ("side", "top"):
        im = Image.open(f"{pre}_{v}.png").convert("RGB"); W, H = im.size; d = ImageDraw.Draw(im); ppm = W / span
        def px(p):
            h = -(p[2] - c[2]); u = (p[1] - c[1]) if v == "side" else -(p[0] - c[0])
            return W / 2 + h * ppm, H / 2 - u * ppm
        for k in range(-40, 41):     # 5 cm grid through the ORIGIN
            x, _ = px((0, 0, -k * 0.05)); d.line([(x, 0), (x, H)], fill=(70, 70, 70) if k else (255, 0, 0))
            _, y = px((-k * 0.05, k * 0.05, 0)); d.line([(0, y), (W, y)], fill=(70, 70, 70) if k else (255, 0, 0))
        for i, (bx, at) in enumerate(S.get("prims", [])):
            a = px((at[0] - bx[0] / 2, at[1] - bx[1] / 2, at[2] + bx[2] / 2)); b = px((at[0] + bx[0] / 2, at[1] + bx[1] / 2, at[2] - bx[2] / 2))
            d.rectangle([min(a[0], b[0]), min(a[1], b[1]), max(a[0], b[0]), max(a[1], b[1])], outline=(255, 140, 0))
        for nm, p, col in pts:
            x, y = px(p); d.ellipse([x - 5, y - 5, x + 5, y + 5], outline=col, width=2); d.text((x + 6, y - 6), nm, fill=col)
        im.save(f"{pre}_{v}_dots.jpg", quality=80)

def gv(p): return "Vector3(%s, %s, %s)" % tuple(("%g" % x) for x in p)
def grip_gd(g):
    s = ['"at": ' + gv(g["at"])]
    if g.get("slide"): s.append('"curl": Vector2(0.6, 0.5)')
    else: s.append('"curl": Vector2(0.95, 0.9)' if g.get("pose") == "pistol" or "axis" in g else '"curl": Vector2(0.85, 0.8)')
    if "axis" in g: s.append('"axis": ' + gv(g["axis"]))
    elif g.get("support"): s.append('"axis": Vector3.FORWARD')
    if g.get("pose") == "pistol": s.append('"edge": Vector3.FORWARD')
    s.append('"reach": %g' % g["reach"])
    for k in ("slide", "support", "second_only"):
        if g.get(k): s.append('"%s": true' % k)
    if g.get("pose"): s.append('"pose": "%s"' % g["pose"])
    return "{" + ", ".join(s) + "}"
if __name__ == "__main__":
    if sys.argv[1] == "overlay": overlay(sys.argv[2], sys.argv[3])
    elif sys.argv[1] == "dump": print(json.dumps(SPEC[sys.argv[2]]))

EXTRA = {
 "revolver": {"glb": "res://props/revolver/revolver.glb", "shot_db": 1.0,
   "why": "a Colt Python class six-shot double-action revolver (.38 Special loads in a .357 Magnum cylinder), empty (data/firearms/firearms.json: 1.2 kg)",
   "sfx": '{"shots": ["gun_rifle_mosin_1", "gun_rifle_mosin_2"], "shot_pitch": 1.25, "dry": "gun_dryfire_2", "rack": "gun_mag_out_2", "chamber": "gun_mag_in_1", "load": "gun_shell_insert_1"}'},
 "desert_eagle": {"glb": "res://props/desert_eagle/desert_eagle.glb", "mag_glb": "res://props/desert_eagle/desert_eagle_mag.glb", "shot_db": 3.0,
   "why": "a Desert Eagle Mark XIX class .44 Magnum pistol with a loaded 8-round magazine (data/firearms/firearms.json: 2.0 kg)",
   "sfx": '{"shots": ["gun_pistol_ppq_1", "gun_pistol_ppq_2", "gun_pistol_ppq_3", "gun_pistol_ppq_4"], "shot_pitch": 0.78, "dry": "gun_dryfire_2", "rack": "gun_chamber_3", "chamber": "gun_chamber_1", "mag_in": "gun_mag_in_1", "mag_out": "gun_mag_out_2"}'},
 "ak47": {"glb": "res://props/ak47/ak47.glb", "mag_glb": "res://props/ak47/ak47_mag.glb", "shot_db": 1.5,
   "why": "an AKM class 7.62×39 rifle with a loaded 30-round magazine (data/firearms/firearms.json: 3.6 kg)",
   "sfx": '{"shots": ["gun_rifle_ar15_1", "gun_rifle_ar15_2", "gun_rifle_ar15_3", "gun_rifle_ar15_4"], "shot_pitch": 0.88, "dry": "gun_dryfire_1", "rack": "gun_chamber_2", "chamber": "gun_chamber_1", "mag_in": "gun_mag_in_2", "mag_out": "gun_mag_out_1", "selector": "gun_switch_click_1"}'},
 "mp5": {"glb": "res://props/mp5/mp5.glb", "mag_glb": "res://props/mp5/mp5_mag.glb", "shot_db": 0.0,
   "why": "an MP5A3 class 9 mm submachine gun with a loaded 30-round curved magazine (data/firearms/firearms.json: 3.1 kg)",
   "sfx": '{"shots": ["gun_pistol_ppq_1", "gun_pistol_ppq_2", "gun_pistol_ppq_3", "gun_pistol_ppq_4"], "shot_pitch": 1.04, "dry": "gun_dryfire_1", "rack": "gun_chamber_2", "chamber": "gun_chamber_1", "mag_in": "gun_mag_in_2", "mag_out": "gun_mag_out_1", "selector": "gun_switch_click_1"}'},
 "pulse_pistol": {"glb": "res://props/pulse_pistol/pulse_pistol.glb", "shot_db": -3.0,
   "why": "the AURELION pulse pistol (game): a built-in 12-shot cell, no cartridge (data/firearms/firearms.json: 1.4 kg)",
   "sfx": '{"shots": [], "rack": "", "chamber": "", "synth": "pew", "shot_pitch": 1.35, "dry": "gun_dryfire_1"}'},
 "heavy_cannon": {"glb": "res://props/heavy_cannon/heavy_cannon.glb", "shot_db": 6.0,
   "why": "the HEAVY ARMS energy cannon (game): a charged cell, a plasma bolt (data/firearms/firearms.json: 9.0 kg)",
   "sfx": '{"shots": [], "rack": "", "chamber": "", "synth": "pew", "shot_pitch": 0.4, "dry": "gun_dryfire_2"}'},
}
EXTRA.update({
 "henry_lever": {"glb": "res://props/henry_lever/henry_lever.glb", "shot_db": 2.0,
   "why": "a Henry Big Boy class lever-action rifle in .357 Magnum / .38 Special, a 10-round tube, empty (data/firearms/firearms.json: 3.6 kg)",
   "sfx": '{"shots": ["gun_rifle_mosin_1", "gun_rifle_mosin_2", "gun_rifle_mosin_3", "gun_rifle_mosin_4"], "shot_pitch": 1.12, "dry": "gun_dryfire_2", "rack": "gun_shotgun_pump_1", "chamber": "gun_shotgun_pump_2", "load": "gun_shell_insert_1"}'},
 "double_barrel": {"glb": "res://props/double_barrel/double_barrel.glb", "shot_db": 3.0,
   "why": "a side-by-side 12 gauge double-barrel shotgun, empty (data/firearms/firearms.json: 3.3 kg)",
   "sfx": '{"shots": ["gun_shotgun_model12_1", "gun_shotgun_model12_2", "gun_shotgun_nova_1", "gun_shotgun_nova_2"], "dry": "gun_dryfire_2", "rack": "gun_mag_out_2", "chamber": "gun_mag_in_1", "load": "gun_shell_insert_1"}'},
 "grenade_launcher": {"glb": "res://props/grenade_launcher/grenade_launcher.glb", "shot_db": 0.0,
   "why": "a single-shot 40 mm grenade launcher (GL-06 class), empty (data/firearms/firearms.json: 2.8 kg)",
   "sfx": '{"shots": ["gun_shotgun_nova_1", "gun_shotgun_nova_2"], "shot_pitch": 0.6, "dry": "gun_dryfire_2", "rack": "gun_mag_out_2", "chamber": "gun_mag_in_1", "load": "gun_shell_insert_1"}'},
})
def gd(kind):
    S = SPEC[kind]; E = EXTRA[kind]; o = []
    o.append('\t"%s": {"glb": "%s",%s' % (kind, E["glb"], (' "mag_glb": "%s",' % E["mag_glb"]) if "mag_glb" in E else ""))
    o.append('\t\t"muzzle": %s, "rear": %s, "port": %s,' % (gv(S["muzzle"]), gv(S["rear"]), gv(S["port"])))
    o.append('\t\t"slide": %s, "com": %s,' % (gv(S["slide"]), gv(S["com"])))
    o.append('\t\t"grips": [' + (",\n\t\t\t".join(grip_gd(g) for g in S["grips"])) + '],')
    line = []
    if "mag_seat" in S: line.append('"magwell": true, "mag_seat": %s, "mag_rake": 0.0, "mag_top": %g, "mag_kind": "%s"' % (gv(S["mag_seat"]), S["mag_top"], S["mag_kind"]))
    else: line.append('"magwell": false')
    if S.get("energy"): line.append('"energy": true')
    line.append('"round": "%s", "part": "%s"' % (S["round"], S["part"]))
    if "stock" in S: line.append('"stock": ' + gv(S["stock"]))
    line.append('"shot_db": %g' % E["shot_db"])
    if "load_port" in S: line.append('"load_port": %s, "load_into": %s' % (gv(S["load_port"]), gv(S.get("load_into", (0.0, 0.0, -1.0)))))
    if "lever" in S: line.append('"lever_pivot": %s, "lever_deg": %g, "slide_dir": %s' % (gv(S["lever"]["pivot"]), S["lever"]["deg"], gv(S["lever"]["dir"])))
    if "brk" in S: line.append('"hinge": %s, "break_deg": %g, "chambers": [%s], "cyl_axis": Vector2(0, %g), "cyl_pivot": Vector2(0, %g)' % (gv(S["brk"]["hinge"]), S["brk"]["deg"], ", ".join(gv(c) for c in S["brk"]["chambers"]), S["muzzle"][1], S["brk"]["hinge"][1]))
    if "cyl_swing" in S: line.append('"cyl_swing": %g' % S["cyl_swing"])
    if "cyl" in S:
        c = S["cyl"]; line.append('"cyl_axis": Vector2(%g, %g), "cyl_pivot": Vector2(%g, %g), "cyl_r": %g, "cyl_bore_deg": %g, "cyl_z": %g' % (c["axis"] + c["pivot"] + (c["r"], c["bore_deg"], c["z"])))
    if "readout" in S: line.append('"readout": Transform3D(Basis(Vector3.RIGHT, deg_to_rad(-35.0)), %s), "beam": Color(%g, %g, %g)' % ((gv(S["readout"]),) + tuple(S["beam"])))
    o.append("\t\t" + ", ".join(line) + ",")
    o.append('\t\t"prims": [' + ", ".join('{"box": %s, "at": %s}' % (gv(b), gv(a)) for b, a in S["prims"]) + '],')
    o.append('\t\t"why": "%s",' % E["why"])
    o.append('\t\t"sfx": %s},' % E["sfx"])
    return "\n".join(o)
if __name__ == "__main__" and sys.argv[1] == "gd":
    for k in sys.argv[2:]: print(gd(k))
