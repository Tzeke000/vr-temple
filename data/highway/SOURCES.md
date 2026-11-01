# INTERSTATE interchanges — sources + licences

| file | place | source | fetched | licence |
|---|---|---|---|---|
| `nj_turnpike_15e.json` | NJ Turnpike Exit 15E (I-95 × US 1-9 / US 1-9 Truck / the Pulaski Skyway, Raymond Blvd + Doremus Ave), Newark–Kearny NJ: 800 m square centred 40.7352 N, 74.1238 W | OpenStreetMap via Overpass API (`osm_fetch.py … majorroads`: motorway, trunk, primary–tertiary + links; bbox 40.730–40.760 N, 74.150–74.100 W) → `tools/city2/osm_highway.py --lat 40.7352 --lon -74.1238 --size 800` | 2026-11-01 | ODbL 1.0 |

Why 15E and not 15W (the I-280 junction, 2 km north): in OSM 15W is a toll-plaza trumpet with 29 ramps, 13 bridges and
nothing above layer 1; 15E in the same dump has 46 ramps, 20 bridges, layer-2 decks (the Pulaski Skyway over the
Turnpike viaduct over the ramps) and 25 ramps with `destination` sign text inside the 800 m square.

**Credit (in CREDITS.txt + in-game credits):** "Map data © OpenStreetMap contributors, ODbL" (the JSON's `credit`).

**ODbL:** the JSON is a *Derivative Database* of OpenStreetMap, offered under the ODbL 1.0 (this file + the plain JSON
in the game data are the offer). The deck heights, piers, gantry placement and pad spot are derived by the converter
(OSM has only `layer`/`bridge`). Share-alike covers the DATA only, not our code or the generated meshes (a "Produced
Work"). The raw Overpass dump is NOT committed (cache: `/data/projects/vr_iris/research/city2_osm/interstate_nj/`).
