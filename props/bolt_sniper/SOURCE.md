# props/bolt_sniper — the working BOLT SNIPER (rifle6b-1114, DK-49)
- Model: Poly Haven "Bolt Action Rifle 7.62" — https://polyhaven.com/a/bolt_action_rifle_7_62 — CC0 1.0 (no attribution required;
  credited anyway in CREDITS.txt). Source files: /data/assets_staging/models_6b/bolt_action_rifle_7_62/.
- Changes (Iris, tools/rifle6b/cut_rifles.py `bolt`, Blender 5.2 headless): turned +90° about up (its +X muzzle → Godot −Z), origin
  moved to the wrist of the stock (old x −0.32, y −0.03); **Frame** = body + cheek wrap + trigger + PU-style scope (decimated 45 %),
  **Bolt** = its two bolt meshes (slides back by the slide value × 9 cm — no lift/rotation stage yet), a separate 5-round **box
  magazine** GLB (the loose parts under the receiver, decimated 50 %), **Round** = its loose 7.62 cartridge (hidden; the ejected
  case). Textures re-encoded 1K JPEG. Hand-placed COL_* boxes.
- The scope picture is built in code (firearm.gd `_build_scope`, scripts/scope_lens.gdshader): 3.5× (the PU's real magnification).
