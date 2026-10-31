# CITY v2 districts — sources + licences

| file | place | source | fetched | licence |
|---|---|---|---|---|
| `midtown_nyc.json` | Midtown Manhattan, 600 m square centred 40.7536 N, 73.9832 W (Bryant Park / 5th Ave & 42nd St) | OpenStreetMap via Overpass API (buildings, building:part, highway, leisure=park) | 2026-10-31 | ODbL 1.0 |
| `loop_chicago.json` | Chicago Loop, 600 m square centred 41.8807 N, 87.6298 W (Clark & Monroe) | same | 2026-10-31 | ODbL 1.0 |

**Credit (in CREDITS.txt + in-game credits):** "Map data © OpenStreetMap contributors (ODbL 1.0) — https://www.openstreetmap.org/copyright".

**ODbL:** these JSON files are *Derivative Databases* of OpenStreetMap (a whole district is far over the
"substantial" threshold), so they are themselves offered under the ODbL 1.0 — this file + the plain JSON in the game
data count as the offer of the derived database. Share-alike covers the DATA only, not our code, art or the generated
meshes (a "Produced Work"). Raw Overpass dumps are NOT committed (cache: `/data/projects/vr_iris/research/city2_osm/`).
(Research + citations: `/data/projects/vr_iris/research/city2_research_2026-10-31.md` §4.)

**Regenerate / add a city** (any place — a bbox + a centre):
```
python3 -I ~/IRIS/scripts/lyric_scenes/real/rooftop/osm_fetch.py S W N E <cache>/<name> all      # Overpass (mirrors, retries)
<venv with shapely ≥ 2.1>/bin/python -I tools/city2/osm_district.py <cache>/<name>/osm.json data/city2/<name>.json \
    --lat LAT --lon LON --size 600 [--scale 1.0] [--hcap 450] --name "…"
python3 -I tools/city2/plan_preview.py data/city2/<name>.json /tmp/plan.png        # top-down check
IRIS_CITY2=<name> (or --city2=<name>) → the game builds it at world.gd CITY2_POS; scenes/city2_test.tscn alone
```

**Third-party 3D assets:** none — every module is generated in code. Candidate CC0 kits checked for later (Quaternius
Downtown City MegaKit, Kenney city kits, KayKit City Builder Bits, ambientCG / Poly Haven textures): see the research
file's ASSETS table (all CC0 as checked 2026-10-31; Poly Pizza is per-model CC0/CC-BY).
