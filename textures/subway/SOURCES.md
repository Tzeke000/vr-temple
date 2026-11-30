# textures/subway — the Row Line's real materials (subway2, 2026-11-01)

Zeke 11-01: "materials must look like what they are (concrete beams = concrete texture etc.)". Scanned / photo-based PBR
sets from **ambientCG** (https://ambientcg.com), all **CC0 1.0** (public domain — no attribution required; credited anyway
in CREDITS.txt). Downloaded 2026-11-01 as the 1K-JPG packs (`https://ambientcg.com/get?file=<id>_1K-JPG.zip`, raw packs in
/data/projects/vr_iris/downloads/subway2_tex/). Changes: albedo + OpenGL normal kept at 1024 px, roughness downscaled to
512 px (grey), re-saved as JPEG q88. scripts/subway.gd maps them WORLD-TRIPLANAR (`TEX`: metres per repeat) so every box
gets the right scale with no UVs.

| file prefix | used for | ambientCG asset | repeat |
|---|---|---|---|
| concrete_ | roof slabs, transverse beams, columns (cta/toei/rta), ties, passage ceilings | Concrete034 | 2.0 m |
| lining_ | the tunnels' cast walls, roof + invert | Concrete046 | 2.5 m |
| floor_ | NYC + Chicago platforms, stair treads, passage floors | Concrete048 | 1.6 m |
| tile_ | tiled station + passage walls (3×6 in "subway" tile; tinted per system) | Tiles010 | 0.6 m |
| terrazzo_ | Tokyo + Dubai platforms / floors | Tiles043 | 1.2 m |
| tactile_ | the 60 cm yellow tactile warning strip along every platform edge | TactilePaving005 | 0.6 m |
| ballast_ | track ballast | Gravel040 | 0.9 m |
| steel_ | NYC's painted steel H-columns (tinted green), fixture housings, handrails | Metal038 | 1.2 m |
| rail_ | rails (rusty sides) | Metal041B | 0.6 m |
| dark_ | railings, sign posts + panels, stair nosings | Metal027 | 0.8 m |

## subway-1105 (look pass, W10 "REALISTIC")
| file | used for | source |
|---|---|---|
| wood_albedo/normal/rough | bench slats | ambientCG **Wood066** 1K-JPG (CC0 1.0); rough downscaled to 512 |
| grime.png | leaks down the walls (left half), gum + dirt on the platform, brake dust between the rails | ours, from ambientCG **Leaking003** + **ChewingGum001** opacity/colour (CC0 1.0) |
| signs_atlas.png | mosaic name tablets, name signs, column plates, direction/exit signs (per station; rects in data/subway/signs_atlas.json) | ours (CC0), `tools/city2/subway_signs.py`; Liberation Sans Bold (OFL 1.1) |
Raw packs: /data/projects/vr_iris/downloads/subway1105/. All imported VRAM-compressed (compress/mode=2; the atlas BPTC high quality).
