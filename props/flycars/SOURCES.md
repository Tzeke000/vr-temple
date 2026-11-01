# props/flycars — Lumen's flying cars (2026-11-01, Zeke: "7 flying cars, each a different model")

Converted by `/data/projects/vr_iris/world_objects/flycars/build_flycars.py` (Blender 5.2 headless, one job at a time) from
Sketchfab downloads fetched with the licence gate (`lyric_scenes/lib/assets/fetch.py`: CC0 / CC-BY only, checked from the
site's metadata before download; each in `/data/projects/vr_iris/downloads/flycars_1101/<slug>/` with its SOURCE.json).
Changes made (all models): junk removed (backdrop plates, animation), meshes joined, re-oriented (nose = −Z = Godot
forward), centred, belly at y 0, scaled to a true length (4.6–5.6 m), identical materials merged, DECIMATED to ≤ 14k
triangles where the original was larger, textures ≤ 1024 px. Each also has a `<name>_far.glb`: one vertex-colour surface
(base colour × texture baked per face), ~1.2–4k triangles, drawn past 70 m. Godot generates LODs of the near model on import.

| file | in game | original | author | licence | tris (src → near / far) |
|---|---|---|---|---|---|
| skyliner.glb | car 0 | "Hover car" https://sketchfab.com/3d-models/hover-car-703eba5d2b60405dbeaf53552331ec24 | Ihor SDK | CC BY 4.0 | 47.6k → 13.7k / 1.2k |
| airspeeder.glb | car 1 | "Airspeeder" https://sketchfab.com/3d-models/airspeeder-b9750cb9f120484a9c0bd9e85e0af6e6 | dylanheyes | CC BY 4.0 | 23.3k → 13.7k / 1.2k |
| atra.glb | car 2 | "ATRA" https://sketchfab.com/3d-models/atra-891bc0a319ad4ac4a111c6d2b67ffd9b | jah3d | CC BY 4.0 | 24.4k → 13.7k / 1.7k |
| glider.glb | car 3 | "a8 glider hovercar" https://sketchfab.com/3d-models/a8-glider-hovercar-0b11e1f69f3249e597193a33b0967c4f | amogusstrikesback2 | CC BY 4.0 | 13.2k → 13.2k / 1.6k |
| raven.glb | car 4 | "Hover Car" https://sketchfab.com/3d-models/hover-car-6271fd53935241398adb496b5bee14f5 | ReiSakisaka | CC BY 4.0 | 16.4k → 13.7k / 4.0k |
| wedge.glb | car 5 | "Floating Futuristic Cyber Car JFG" https://sketchfab.com/3d-models/floating-futuristic-cyber-car-jfg-7d7f9ca7082d4df0aecb7c4ac692d8d1 | Jesus Fernandez Garcia | CC BY 4.0 | 2.9k → 2.9k / 1.2k |
| davis.glb | car 6 | "Futuristic Car" https://sketchfab.com/3d-models/futuristic-car-61f388fc0abd44d4b811de0e5aeebf51 | Dev Anand | CC BY 4.0 | 21.6k → 13.7k / 1.2k |

CC BY 4.0: https://creativecommons.org/licenses/by/4.0/ — credited in ../../CREDITS.txt (settings ▸ credits).
`flycars_built.json` = the build's own record (sizes, triangle counts, source metadata).
