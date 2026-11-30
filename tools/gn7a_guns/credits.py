# credits.py KIND… — write props/<kind>/SOURCE.md from the download's SOURCE.json (author, url, licence) + the changes made (CC BY 4.0:
# changes must be indicated), and print the CREDITS.txt line for each. Run from the project root.
import json, sys, os
A = os.environ.get("GN7A_ASSETS", "/data/projects/vr_iris/assets_in/sf_guns_1116")
CUTS = json.load(open("tools/gn7a_guns/cuts.json"))
CHANGES = {
 "revolver": "scaled as-is (metres); the GRIP was modelled skewed ~22° to the left — rolled straight about the bore; the drum + ejector star + ejector rod + crane separated as the moving part `Cylinder` (it turns a chamber per shot and swings out LEFT on the crane); origin moved to the grip. REPLACES the Colt Navy 1851 body (that model stays credited for the static exhibit).",
 "mp5": "the scene's ground plane, icosphere and exploded 'part pile' removed; scaled cm → m, turned 180° (the source faced +Z); the magazine separated as its own model (props/mp5/mp5_mag.glb); a small COCKING-HANDLE peg added at the front-left of the cocking tube (`Bolt`, made by Iris, CC0 — the source has none as a separate piece); origin moved to the pistol grip.",
 "ak47": "the loose display cartridge removed; scaled cm → m, turned 180°; the bolt carrier separated (`Bolt`, the charging handle), the trigger (`Trigger`, pivot at its top) and the magazine (props/ak47/ak47_mag.glb); origin moved to the pistol grip.",
 "desert_eagle": "the loose display bullet + case removed; scaled cm → m, turned 180°; the slide + its bolt/rear sight/safety separated (`Slide`), the trigger (`Trigger`) and the magazine (props/desert_eagle/desert_eagle_mag.glb); origin moved to the grip.",
 "pulse_pistol": "scaled to 0.30 m, turned 180°, decimated to 60 % of its faces, textures downscaled to 512 px; origin moved to the rear grip. Used as the game's AURELION pulse pistol (an energy weapon).",
 "henry_lever": "scaled cm → m, turned 180°; the LEVER separated as the moving part `Lever` (it swings down to work the action); origin moved to the stock's wrist. (Used as a lever rifle in .357/.38 — the label says LEVER RIFLE.)",
 "double_barrel": "scaled to 1.14 m, turned 90° (the source lay along X); the model is posed BROKEN OPEN — the barrels + fore-end were separated as `Barrels` and turned 23.2° shut about the hinge, so the game can break it open again; origin moved to the stock's wrist.",
 "grenade_launcher": "(guns8e5-1122: the M79 replaces the GL-06) the loose display rounds + the bone-display sphere removed; the skin removed (bind pose = barrel shut); turned 90°; the barrel (+ fore-end, sights) separated as `Barrel` = the faces skinned to the author's barrel bone; origin moved to the stock's wrist.",
 "crossbow": "scaled to 1.0 m across the prod, turned 180° and squared by a MEASURED turn (the source was pitched −12.7° nose-down, rolled −12.7° and yawed −5.3°: tools/xb7a/measure_tilt.py); the modelled STRING removed (the game draws a string it can pull to the nut); the trigger lever (`Trigger`, the tickler) and the nut (`Nut`) separated as moving parts; origin moved to the stock over the tickler. (xb7a-1116)",
 "heavy_cannon": "scaled to 0.95 m, turned 180°; origin moved to the pistol grip. Used as the body of the game's HEAVY ARMS energy cannon (replaces the 'Railgun Energy Cannon' turret body, which stays credited for the static exhibit).",
}
for k in sys.argv[1:]:
    src = CUTS[k]["src"]; S = json.load(open(os.path.join(A, src, "SOURCE.json")))
    lic = "CC BY 4.0 (https://creativecommons.org/licenses/by/4.0/)"
    lk = S.get("licence", S.get("license", ""))                 # (guns8e5) sf_download.py writes "license": "CC Attribution"
    assert lk in ("CC-BY", "CC Attribution"), (k, lk)
    prims_at = "scripts/crossbow.gd PRIMS" if k == "crossbow" else 'scripts/firearm.gd LAYOUT["%s"].prims' % k
    what = "a working crossbow" if k == "crossbow" else "a working gun"
    md = f"""# props/{k} — {what} cut from a Sketchfab model (gn7a-1116, list 7A)

- **Source model:** "{S['name']}" by {S['author']} ({S['author_url']}) — Sketchfab, {S['url']} — **{lic}**. Downloaded {S['downloaded']} (licence read from the model's page / API record).
- **Changes (licence: changes must be indicated):** {CHANGES[k]}
- Made by `tools/gn7a_guns/run_cut.sh {k}` (headless Blender 5.2; config `tools/gn7a_guns/cuts.json`, points `tools/gn7a_guns/spec.py`). Textures ≤ 1024 px. No collision meshes in the GLB — the game builds ≤ 4 authored prims ({prims_at}).
"""
    open(f"props/{k}/SOURCE.md", "w").write(md)
    print(f"- \"{S['name']}\" by {S['author']} — Sketchfab, {S['url']} — {lic}.\n  (gn7a-1116) cut into the working {k}{'' if k == 'crossbow' else ' gun'}: props/{k}/ (changes: SOURCE.md there).")
