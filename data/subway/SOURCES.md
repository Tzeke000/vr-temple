# The Row Line — sources + licences

| file | what | source | fetched | licence |
|---|---|---|---|---|
| `row_line.json` | the 4 stations under the real cities: Monroe (CTA Blue, Chicago), Burj Khalifa / Dubai Mall (Dubai Metro Red), 42 St–Bryant Park (NYC B D F M), Tochōmae (Toei Ōedo, Tokyo) — position, track bearing, the street-lift spot | OpenStreetMap via Overpass API (`osm_fetch.py … subway`: railway=station/subway_entrance/platform/subway, indoor=*) | 2026-11-01 | ODbL 1.0 |

The stations' positions + bearings are real; the platform depth (rail top −9.1 m), the platform side, the tunnels between
the cities and the train are ours. Burj Khalifa / Dubai Mall is an ELEVATED station in reality — here it is underground
like the others. **Credit:** "Map data © OpenStreetMap contributors (ODbL 1.0)" (CREDITS.txt). This JSON is a derived
database of OSM, offered under the ODbL 1.0 (as `data/city2/`).

**Regenerate:**
```
python3 -I tools/city2/osm_fetch.py S W N E <cache>/subway_<district id> subway      # each district's bbox (data/city2/SOURCES.md)
<venv>/bin/python -I tools/city2/osm_subway.py data/subway/row_line.json <cache> data/city2
```
