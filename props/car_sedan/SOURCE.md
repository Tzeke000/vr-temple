# props/car_sedan — the city car (LIFT/RESET kiosk, web-glue test)

`sedan.glb` = the "Sedan Body" of **"Generic passenger car pack" by comrade1280** — CC BY 4.0
(https://creativecommons.org/licenses/by/4.0/), https://sketchfab.com/3d-models/generic-passenger-car-pack-20f9af9b8a404d5cb022ac6fe87f21f5
(licence checked at download: /data/iris_assets/cars/sf_passenger_pack/SOURCE.json). Built by `tools/car_sedan/build_sedan.py`
(client-1031, 2026-10-31). Changes: only the sedan + its 4 wheels kept, paint recoloured deep red, re-oriented/centred,
scaled ÷ 1.6 (city.gd draws it × 1.6 → true size 4.36 × 1.94 × 1.34 m). Materials finished at import by `sedan_import.gd`
(clear-coat paint, tinted glass, lamp lenses); reflections from `car_probe.gd`. Credited in ../../CREDITS.txt.
Replaced Kenney's CC0 toy "sedan" (Car Kit 3.1), which had no PBR maps (one flat palette texture) and toy proportions.
