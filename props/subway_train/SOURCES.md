# props/subway_train — the Row Line subway car (2026-11-01, subway2)

Converted by `/data/projects/vr_iris/world_objects/subway_train/build_train.py` (Blender 5.2 headless, one job at a time)
from a Sketchfab download fetched with the licence gate (`lyric_scenes/lib/assets/fetch.py`: CC0 / CC-BY only, checked
from the site's metadata before download) into `/data/projects/vr_iris/downloads/subway2_1101/subway_car_crowbite/`
(with its SOURCE.json). Contact sheet: `/data/projects/vr_iris/research/subway2_1101/train_model_sheet.jpg`.

Changes made: the source is two coupled cars + a gangway — ONE car kept (car A), the other car and the gangway removed;
re-oriented (cab-style end = −Z = Godot forward), centred, cross-section scaled ×0.919 (door 1.93 m, length kept 1:1 =
16.6 m incl. the end diaphragm), interior floor at y 1.10 with rail top at y 0; simple bogies (frames, axles, wheels on
standard gauge) and an underfloor equipment box ADDED (the source has none); window panes split off into one `glass` mesh
(material `window_glass`); the 8 door leaves split into separate nodes `door_<L|R>_<k>_<a|b>` (each with its own panes);
8 materials re-packed into 3 texture atlases + the door material (1024 px JPEG: base / ORM / normal, + emission for the
ceiling lights); DECIMATED (seats, poles, shell separately). No logos or operator names in the textures (none removed).
`car_far.glb`: exterior only, one vertex-colour surface (each face = mean of the source texture over it), for distance.

| file | in game | original | author | licence | tris (src → near / far) |
|---|---|---|---|---|---|
| car.glb (+ car_far.glb) | every Row Line car | "Subway Car" https://sketchfab.com/3d-models/subway-car-16099d2bf71c4e0698a119879eae55f9 | crow (https://sketchfab.com/crow.bite) | CC BY 4.0 | 138.2k for 2 cars; 68.2k for the car kept → 13.5k / 1.3k |

CC BY 4.0: https://creativecommons.org/licenses/by/4.0/ — credited in ../../CREDITS.txt (settings ▸ credits).
`train_built.json` = the build's own record (sizes, door z / width / height, window rects, triangle counts, materials).
