# props/assault_rifle — the working ASSAULT RIFLE (rifle6b-1114, DK-49)
- Model: "AR-181" by Frostoise — Sketchfab, https://sketchfab.com/3d-models/ar-181-f32fe06215434fb2a159d29343079a1e — CC BY 4.0
  (https://creativecommons.org/licenses/by/4.0/). Already in the armory (props/armory/rifle, armory-1108) and in CREDITS.txt.
- Changes (Iris, tools/rifle6b/cut_rifles.py `ar`, Blender 5.2 headless): cut into **Frame** + **Bolt** (the right-side charging knob,
  46 faces — it slides back by the slide value × 7 cm) + a separate **magazine** GLB (`assault_rifle_mag.glb`, the 596 faces of the
  'Scope'-material loose parts under the receiver, re-origined to its centre); hand-placed **COL_*** boxes (receiver, handguard,
  suppressor, grip, stock; magazine). Kept in the armory's frame (muzzle −Z, up +Y), so the rack hook data still fits.
- The red dot sight is NOT in the model: built in code (firearm.gd `_build_red_dot`, scripts/red_dot.gdshader).
- Look check: /data/projects/vr_iris/research/rifle6b_1114/cut_sheet.jpg (top: mag 10 cm out, knob 7 cm back).
- Better model candidates (Sketchfab needs a login — for Iris): "AR15" by wburton, "AK-74M" by FJH (uids in
  state/helpers/assets6b_1114.full.md). Swapping = a new GLB through cut_rifles.py + `firearm.gd LAYOUT["assault_rifle"]`.
