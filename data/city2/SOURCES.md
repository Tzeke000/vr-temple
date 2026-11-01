# CITY v2 districts — sources + licences

| file | place | source | fetched | licence |
|---|---|---|---|---|
| `midtown_nyc.json` | Midtown Manhattan, 600 m square centred 40.7536 N, 73.9832 W (Bryant Park / 5th Ave & 42nd St) | OpenStreetMap via Overpass API (buildings, building:part, highway, leisure=park) | 2026-10-31 | ODbL 1.0 |
| `loop_chicago.json` | Chicago Loop, 600 m square centred 41.8807 N, 87.6298 W (Clark & Monroe) | same | 2026-10-31 | ODbL 1.0 |
| `dubai_downtown.json` | Downtown Dubai, 800 m square centred 25.2000 N, 55.2725 E (Burj Khalifa ↔ Sheikh Zayed Rd), `--region gulf --hcap 850` | same | 2026-11-01 | ODbL 1.0 |
| `shinjuku_tokyo.json` | West Shinjuku, Tokyo, 700 m square centred 35.6900 N, 139.6945 E (Tokyo Metropolitan Govt ↔ the station's west side), `--region japan` | same | 2026-11-01 | ODbL 1.0 |

(Midtown and Chicago were regenerated on 2026-11-01 from the same cached dumps. The only change is that a supertall's slim spire
parts are kept: Midtown gains the Bank of America Tower's spire. `--region nyc` / `chicago`.)

**Credit (in CREDITS.txt + in-game credits):** "Map data © OpenStreetMap contributors (ODbL 1.0) — https://www.openstreetmap.org/copyright".

**ODbL:** these JSON files are *Derivative Databases* of OpenStreetMap (a whole district is far over the
"substantial" threshold), so they are themselves offered under the ODbL 1.0 — this file + the plain JSON in the game
data count as the offer of the derived database. Share-alike covers the DATA only, not our code, art or the generated
meshes (a "Produced Work"). Raw Overpass dumps are NOT committed (cache: `/data/projects/vr_iris/research/city2_osm/`).
(Research + citations: `/data/projects/vr_iris/research/city2_research_2026-10-31.md` §4.)

**Regenerate / add a city** (any place — a bbox + a centre):
```
python3 -I tools/city2/osm_fetch.py S W N E <cache>/<name>          # Overpass (mirrors, retries)
<venv with shapely ≥ 2.1>/bin/python -I tools/city2/osm_district.py <cache>/<name>/osm.json data/city2/<name>.json \
    --lat LAT --lon LON --size 600 [--scale 1.0] [--hcap 450] [--region nyc|chicago|gulf|japan] --name "…"
python3 -I tools/city2/plan_preview.py data/city2/<name>.json /tmp/plan.png        # top-down check
+ one line in scripts/destinations.gd CITIES (a free slot) → a hub pad + its place in the row north of Lumen;
IRIS_CITY2=<name>[,…] (or --city2=…) builds it at start (else on the first visit); scenes/city2_test.tscn shows it alone
```

**Third-party 3D assets:** the street/park TREES are CC0 Poly Haven models (assets/city_trees/SOURCES.md); every
building module is generated in code. Candidate CC0 kits checked for later (Quaternius
Downtown City MegaKit, Kenney city kits, KayKit City Builder Bits, ambientCG / Poly Haven textures): see the research
file's ASSETS table (all CC0 as checked 2026-10-31; Poly Pizza is per-model CC0/CC-BY).
