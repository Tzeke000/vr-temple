# Stone restitution (COR) — what real rock does (2026-11-13, DK-96, Zeke: "turn to physics and do some RESEARCH")

Question: how much should a stone (granite/marble/limestone/sandstone/slate, concrete, brick, asphalt) bounce in LUMEN?
The registry had granite e 0.75 (a `class_estimate`, ~2 m/s), and a hand-deadened stone ball (e ≈ 0.14, Zeke 10-29 "a solid
stone ball shouldn't bounce, especially 3 times"). Answer from measurements:

| pair | normal COR e | impact speed | source (kind) |
|---|---|---|---|
| granite sphere on granite (≈1 m spheres, pendulum) | 0.83 ± 0.06, no speed trend | ≤ 1.5 m/s | Durda et al. 2011, Icarus 211:849 (measured) https://www.astro.umd.edu/~dcr/reprints/durda_icarus211,849.pdf |
| basalt sphere (cm) on basalt slab | 0.79–0.84 | 1.1–1.5 m/s | Durda et al., LPSC 2013 #2263 (measured) https://www.lpi.usra.edu/meetings/lpsc2013/pdf/2263.pdf |
| granite/limestone/sandstone spheres on same-rock slab | 0.86 ± 0.04 | < 1 m/s | Imre et al. 2008, Computers & Geosciences (secondary citation, arXiv 1705.00701) |
| balls of a rock dropped on slabs of the same rock | 0.29 (sandstone) – 0.43 (marble) | lab drops | Ansari, Ahmad, Singh & Singh 2015, J. Afr. Earth Sci. 104:1–5 (abstract only) |
| marble spheres on a plate | e FALLS with impact speed and with smaller diameter (elastic-perfectly-plastic contact) | lab | Rock Mech. Rock Eng. 2018, doi:10.1007/s00603-018-1709-5 |
| granodiorite block on rock, vertical drop | 0.21 | 7.2 m/s | Benoît et al., ICSMGE 2022 paper 408 (measured) https://www.issmge.org/uploads/publications/1/120/ICSMGE_2022-408.pdf |
| same block on compacted fine sand | 0.10 (cube), 0.014 (cuboctahedron) | 7.1 m/s | same (measured) |
| rock on bedrock / hard paving / talus / vegetated soil | 0.33–0.37 / 0.37–0.42 / 0.30–0.33 / 0.28–0.32 | field rockfall, 5–20 m/s | Pfeiffer & Bowen 1989 (CRSP), via the Rocscience RocFall COR table https://www.rocscience.com/help/rocfall/documentation/slope/materials/reference-tables/rocscience-coefficient-of-restitution-table-in-rocfall |
| limestone on limestone face | 0.315 ± 0.06 | quarry | Robotham et al. 1995 (same table) |
| rock on concrete | 0.48 ± 0.19 | field | RocFall user data (same table) |
| sand / soft soil (lit. summary) | 0.07–0.45; soil 0.10–0.12; soft soil 0.10–0.20 | — | Benoît 2022 Table 2 (Peng 2000; Jones 2000) |
| limestone blocks on C25 concrete | Rn varies with impact angle (grazing > 1 from spin) | 7–9 m/s | Wang et al. 2018, NHESS 18:3045 https://nhess.copernicus.org/articles/18/3045/2018/ |

NOT found (stated honestly): curling-stone COR, petanque/bocce boules, brick, stone-on-wood. Those values are inferred.

## The physics in one line
Rock is nearly elastic only at walking-pace contacts (e ≈ 0.8 under 1.5 m/s); by a hand drop (1 m ⇒ 4.4 m/s) the contact
yields/chips and e falls to ~0.3–0.5; by 7 m/s it is ~0.2–0.35. On soil/sand/grass a stone is essentially dead (0.01–0.1).

## What LUMEN uses (Jolt has ONE speed-independent bounce per body, summed with the floor's)
Chosen for the speed a VR hand drops/throws things (3–5 m/s, a ~1 m drop), near-normal impacts, on a rigid rock flat:
- granite **0.40** (paving 0.37–0.42, Ansari 0.29–0.43, between 0.83 @1.5 m/s and 0.21 @7.2 m/s) · marble **0.43** (Ansari's
  top) · limestone **0.32** (Robotham 0.315) · sandstone **0.29** (Ansari's bottom) · slate **0.38** (inferred, granite-like)
- concrete **0.40** (rock on concrete 0.48 ± 0.19, paving 0.40) · asphalt **0.35** (unchanged; paving 0.37–0.42, softer binder)
- brick **0.30** (INFERRED: fired clay is softer/more porous than granite; no measurement found)
- PAIRS (registry convention: hard floors carry +0.34, a prop carries e − 0.34, Jolt sums, absorbent subtracts):
  stone on stone/concrete = e (granite 0.40 ⇒ a 1 m drop hops ~16 cm, then ~2.5 cm, then still — "one small hop", not three)
  · stone on wood ≈ e − 0.04 (inferred: wood is softer — real value probably lower, ~0.2; not measured)
  · stone on grass/soil/sand ⇒ 0 (dead) — matches 0.01–0.1 measured on sand/soil.
The 10-29 per-ball deadening (e ≈ 0.14) is removed: the stone ball now follows granite. The coop BOULDER keeps a declared
dead override (four-hand lowering must not hop; a 139 kg angular block's field e is ~0.2–0.35 anyway).
Better later (not built): a speed-dependent bounce (e ≈ 0.75 at 1 m/s → 0.25 at 7.5 m/s, an interpolation between the
measured endpoints) via a contact callback.
