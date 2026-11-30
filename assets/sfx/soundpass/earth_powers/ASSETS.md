# earth_powers — LUMEN earth-power sounds (7A, e7a-earth-1115) — PLACEHOLDER PICKS, not Zeke's yet

Copied unchanged from Iris's 7B freesound pass (`/data/projects/vr_iris/assets_in/sounds_1115/`, CREDITS.tsv there; fetched with
`tools/freesound.py`, licence-checked CC0 / CC-BY). Wired in `scripts/earth_sfx.gd` (SOUNDS). Zeke picks the real ones.

| file | event | freesound id | title | author | licence | source |
|---|---|---|---|---|---|---|
| earth_rock_rumble.ogg | surf start, a rock sinking back | 389726 | Rolling Rocks 10 | Uminari | CC-BY 4.0 | https://freesound.org/people/Uminari/sounds/389726/ |
| earth_rock_throw_whoosh.ogg | a throw-release / flick launch, the dash | 475131 | FX - Swoosh - Super Heavy | bolkmar | CC0 | https://freesound.org/people/bolkmar/sounds/475131/ |
| earth_rock_impact.ogg | a rock breaks (clash, scenery), the crack | 574449 | Pushing Large Stones Down Shoreline on Stony Beach 2 | F.M.Audio | CC-BY 4.0 | https://freesound.org/people/F.M.Audio/sounds/574449/ |
| earth_stone_wall_rise.ogg | a grounded structure / jump pillar rises (first ~1.2 s) | 29986 | stone_on_stone.aif | thanvannispen | CC-BY 4.0 | https://freesound.org/people/thanvannispen/sounds/29986/ |
| earth_ground_stomp.ogg | Stomp, the jump launch | 682876 | Footstomp_Mulch.wav | drewsimko | CC0 | https://freesound.org/people/drewsimko/sounds/682876/ |

CC-BY credit lines (for the credits screen): "Rolling Rocks 10" by Uminari, "Pushing Large Stones Down Shoreline on Stony Beach 2"
by F.M.Audio, "stone_on_stone.aif" by thanvannispen — all CC BY 4.0 via freesound.org.

Still MISSING (want, not found yet): a disc/rock SLIDE scrape loop (surf), a short dry rock CRACK (the glass-style split; the impact
file is a heavy tumble), a dash ground-burst (a debris spray), a deep "summon" thud for the Wall.

## (sn7a-1116) REAL earth sounds — e7a's missing slide loop / dry crack / wall thud + a real pillar rise

| file | event | freesound id | title | author | licence | source | changes |
|---|---|---|---|---|---|---|---|
| earth_slide_loop.ogg | surfing a disc — LOOP (earth_sfx.gd LOOPS.slide) — sn7b: a 2.0 s body (was Mediaman57 347149, 0.28 s) | 29986 | stone_on_stone.aif | thanvannispen | CC BY 4.0 | https://freesound.org/people/thanvannispen/sounds/29986/ | cut 0.75–2.9 s LOOP (0.15 s cross-fade) |
| earth_crack.ogg | a rock EXPLODES: the dry crack (SOUNDS.crack) | 17289 | luffy_earth1.wav | luffy | CC BY 4.0 | https://freesound.org/people/luffy/sounds/17289/ | cut 0.0–0.23 s |
| earth_wall_thud.ogg | Wall/Cube summon thud, pitched 0.7 (SOUNDS.thud, layered on rise_big) — sn7b: its own recording (was a re-cut of 574449) | 513694 | impact-stone-heavy.wav | kasparsj | CC0 | https://freesound.org/people/kasparsj/sounds/513694/ | cut 0.0–0.85 s |
| earth_dash_debris.ogg | the rock-debris burst behind a DASH (SOUNDS.dash_burst, layered on dash) — sn7b | 424997 | Rocks - Effects - Source Recordings - 05 | GregorQuendel | CC BY 4.0 | https://freesound.org/people/GregorQuendel/sounds/424997/ | cut 0.0–0.7 s |
| earth_pillar_rise.ogg | a pillar / wall / cube rises (SOUNDS.rise, rise_big) | 560304 | large stone rubs grinds on stone | Garuda1982 | CC BY 4.0 | https://freesound.org/people/Garuda1982/sounds/560304/ | cut 1.25–3.05 s |

Changes (all): cut from the original (range in the table), mono 44.1 kHz, faded, level-matched to the file each replaces (loudest 100 ms window), Ogg Vorbis q5; loops cross-faded. Built by `tools/soundpass/real_1116_build.py` (deterministic) from Iris's 11-16 Freesound picks (`/data/projects/vr_iris/assets_in/sounds_1116/CREDITS.tsv`, and for the sn7b rows `sounds_1116b/CREDITS.tsv`; licence-checked CC0 / CC-BY).
