# credits.py — (s7b-1116, list 7B) props/sight_*/SOURCE.md from each download's SOURCE.json + the changes (CC BY 4.0: changes must be
# indicated). The in-game items carry GENERIC names (no brand); the credit names the author and the model's published title.
import json, os
A = os.environ.get("S7B_ASSETS", "/data/projects/vr_iris/assets_in/sf_sights_7b")
K = {"red_dot_generic": ("sight_red_dot", "RED DOT", ""),
     "holo_exps3": ("sight_holo", "HOLO-3", " the maker's logo + name lettering on the left side and the logo on the front painted over (all its textures)."),
     "reflex_romeo3": ("sight_reflex_r3", "REFLEX R3", " the maker's name + logo lettering on the left side painted over (all its textures)."),
     "reflex_mro": ("sight_reflex_mro", "REFLEX MRO", " the maker's name on the mount painted over (all its textures).")}
for k, (pid, name, logo) in K.items():
    S = json.load(open(os.path.join(A, k, "SOURCE.json"))); assert S["licence"] == "CC-BY", k
    lic = "CC BY 4.0 (https://creativecommons.org/licenses/by/4.0/)"
    md = f"""# props/{pid} — the game's "{name}" gun sight (s7b-1116, list 7B)

- **Source model:** "{S['name']}" by {S['author']} ({S['author_url']}) — Sketchfab, {S['url']} — **{lic}**. Downloaded {S['downloaded']} (licence read from the model's API record).
- **Changes (licence: changes must be indicated):** turned so the optical axis is −Z and scaled to a real length, the rail clamp's bottom moved to the origin under the optical axis; the glass removed (the game draws its own reticle glass); joined + decimated to ≤ 3000 faces; textures ≤ 1024 px JPEG;{logo or ' nothing else.'}
- The in-game item has a GENERIC name ("{name}"); no maker's trademark is used for it. Made by `tools/s7b_sights/run.sh {k}` (headless Blender; config `tools/s7b_sights/sights.json`). No collision mesh — the game builds one box (scripts/gun_sight.gd).
"""
    open(f"props/{pid}/SOURCE.md", "w").write(md)
    print(f"- \"{S['name']}\" by {S['author']} — Sketchfab, {S['url']} — {lic}.\n  (s7b-1116) the {name} gun sight: props/{pid}/ (changes: SOURCE.md there).")
