#!/bin/bash
# vr.sh — ONE entry point for the VR temple physics/game work (Iris, 10-24). Everything that took many tool calls today.
#   vr.sh cc                      compile EVERY game script (bots/server never load rig_xr/player_flat — parse errors hide)
#   vr.sh up [secs]               offline test bot on ctl :7795 (cloth on); `vr.sh kill` to stop
#   vr.sh test NAME [NAME..]      run offline suite(s) (harness/NAME.py) on a fresh bot each → PASS/FAIL summary
#                                 (a suite marked "# vr.sh: no-bot" runs its own game process — e.g. bee.py)
#   vr.sh test all                every offline suite (~15 min)
#   vr.sh mp NAME [NAME..]        multiplayer suite(s) (harness/mp/NAME.py): local server :7801 + me :7795 + Tester :7796
#   vr.sh mp all                  every MP suite with a PASS/FAIL line
#   vr.sh regress                 cc + all offline + all MP — run BEFORE any deploy that touched physics/net
#   vr.sh deploy                  cc gate → export LinuxServer+Windows → CLIENT SMOKE gate → temple server → my body → tower pck
#                                 (if game closed). SKIP_CLIENTSMOKE=1 skips the smoke gate (say why)
#   vr.sh clientsmoke [tower|win101]  the REAL exported Windows client run like a player (session 0 over ssh: no window, no
#                                 focus) ×3 against a private test server here: first frame drawn, online + welcomed, no hang
#                                 report; a hang ⇒ the watchdog report + every thread's named native stack (~3 min)
#   vr.sh clienthang [tower] [pid]  DEBUG a frozen client that's running now: dump it, name the Godot frames of every thread
# ── added 11-02 (client-load-1102: loading screen before the build, GPU auto-detect, client debug panel) ──
#   vr.sh clientsmoke             + each run must show "[load] loading screen up … (before the world build)" ahead of "[launch]";
#                                 the PASS line prints the screen / first frame / online / world-in times
#   vr.sh unit                    + unit/gpu_profile_unit.gd: GPU name → preset, first launch / new GPU / custom, renderer
#                                 override file, the watchdog's hang → D3D12 fallback, debug-panel helpers
#   in game: F9 debug panel (Settings ▸ Debug in VR), F10 copy diagnostics → clipboard + user://diagnostics/;
#            user://renderer_override.cfg = the renderer choice (Settings ▸ Graphics ▸ Renderer; watchdog fallback)
#   vr.sh probe FILE.gd           run a SceneTree script in a BARE Jolt project (repro engine behaviour away from the game)
#                                 GAME_PHYS=1 ⇒ with the game's [physics] settings (90 Hz, slop 0.002, speculative 0.005)
#   vr.sh perf [secs]             CPU% of the offline bot over N s (A/B with env, e.g. IRIS_NO_CLOTH=1 vr.sh perf)
#   vr.sh cmd '{"cmd":"state"}'   one control-socket command to the offline bot (any rig_iris.gd command)
#   vr.sh xr [touch_steamvr|touch_plus|index|all]   VR INPUT suite vs a SIMULATED HEADSET (Monado, null compositor,
#                                 scripted Touch/Touch Plus/Index controllers; game renders on the V100) — harness/xr/
#   vr.sh xr ik                   arm/wrist/neck joint sweep (twist + limits) on the real IK, in VR against the sim
#   vr.sh xr web                  SUPERPOWER controls (webs: grab wins, fire/stick/let go, pull→fling table, web balls +
#                                 glue, wall cling; flight: fists) with real Touch input against the sim (~4 min)
#   vr.sh xr touch                MY BODY vs a real VR hand/head (VR client JOINED to a local MP world with my bot): touch onset
#                                 gap, head approach, hand through my cable, pushing my clamp, holding + shaking my hand (~4 min)
#   vr.sh xr body                 MY BODY + AVATARS (10-27, spec §1/§2): tap vs slap on my eye, thruster only on my own power,
#                                 eye lettering/sides/glass, crouch knees+hips, own head shadow, contextual laser, mirror back +
#                                 per-player quality (~3 min; in regress)
#   vr.sh xr mech                 GRAB + MECHANISMS (10-27, spec §3/§6; bug pass 3 real numbers): punch ≠ grab, Moon jump arc/hang
#                                 time/μ·g grip, ice (wet-ice μ 0.08 shuffle, v²/2μg slide, v/μg turn),
#                                 walking friction, seesaw single axis, flag strike + grab, slime look stills (~5 min; in regress)
#   vr.sh test textile            TEXTILES + FLAG (bug pass 4): cloth lab — flat drop / slap settle / fan + breeze / two-corner
#                                 hang per textile (chiffon 26, poplin 104, flag 150, denim 400 g/m²), pole flag stops + pins hold (~4 min)
#   vr.sh test mech               the DOOR: a slam keeps its speed to the jamb stop, hinge friction glide (in test all)
#   vr.sh test water              WATER (10-27, spec §5): beaker fills by immersion (mouth-up floods, mouth-down traps air), weir
#                                 pour rate, stream into another vessel, puddles (film, edge run-off, 10 s idle → shrink), dye
#                                 mixing (Beer–Lambert), toy boat floats/rights/floods, yellow foam ball no springboard (~4 min)
#   vr.sh test stations           STATIONS (10-27, spec §7/§4): scale footprint + lb, 10-can pyramid + ball reset, acrylic dice,
#                                 sword/dagger mass model + hilt grab, HATCHET bite, mic rigid in its clip + docked=off + PA
#                                 self-monitor, precise chess grabs, easel canvas prop, potion in its bulb, lantern weight (~3 min)
#   vr.sh mp stationsmp           the dummy + heavy bag claimed by a nearby hand (no punch lag), the mic carried with its stand
#                                 on every peer (in mp all)
#   vr.sh unit                    GDScript unit suites (harness/unit/*.gd: touch grades, avatar head-shadow + eye point)
#   vr.sh xr hold                 HELD THINGS (bug pass 2): two hands don't overlap; two held cans don't pass through each other
#                                 (Jolt contact pairs); an empty hand stops at a held can (~1.5 min; in regress)
#   vr.sh xr up|down              just bring the sim + game up (probe: harness/xr/run/probe.jsonl) / tear down
#                                 (any xr run that FAILS keeps its log as xr/run/fail_<suite>_<date>.txt)
# ── added 10-28 (Zeke: "tools you need — simpler, fewer tokens") ──
#   vr.sh regress --bg            regress DETACHED → run/regress_<stamp>.log (+ run/latest); refuses if a run is active
#   vr.sh bg test|mp|xr|unit ..   any suite command detached the same way (one at a time — port 7795 is shared)
#   vr.sh status                  ≤6 lines: running/done, elapsed, suites done/total, ✗ lines (known flakes marked)
#   vr.sh wait [maxsecs=3600]     block quietly until the latest run ends (or maxsecs), then print status
#   vr.sh flaky SUITE [N=5]       run one suite N× (offline / mp/ / xr/ found by file) → per-check pass rate (G5 2/5)
#   vr.sh history SUITE           last 10 regress rows for a suite (run/history.tsv, appended by every finished regress)
#   vr.sh safe                    deploy pre-check: temple players (via my bot :7790), VRIris.exe on the tower, local suite
#                                 run — ✓/✗; `vr.sh deploy` aborts unless all ✓ (FORCE=1 overrides)
#   known_flakes.txt              `suite check  # note, date` — FAIL lines on these print "(known)"; regress ends "NEW failures: N"
# ── added 10-29 (the big city ×8) ──
#   vr.sh test city_big           THE BIG CITY: districts + colliders, donut hole, arches/keyholes, the moving crane's loop + a web
#                                 riding its hook, a reactive crane (hard vs gentle swing), the train loop, rescue, ground contact
#   vr.sh xr cityperf             render cost at 16 vantages in VR (GPU/CPU ms, draws, prims → xr/run/cityperf_last.json; with
#                                 CITYPERF_BASE=xr/run/cityperf_base.json: CP1–CP3 vs the old city). IRIS_NO_BIG_CITY=1 = old city
#   vr.sh xr cityshots            stills of the districts → /tmp/cityshots/*.png (DOWNSCALE before looking)
# ── added 10-31 (CITY v2, branch city2-1031 — not in regress) ──
#   city2shots.sh OUTDIR [district] [--old|--day]   City v2 district ALONE (scenes/city2_test.tscn, Xvfb :83, no ports/lock):
#                                 stills + render cost at street/30 m/60 m/rooftop vantages → OUTDIR/sheet.jpg (≤ 900 px);
#                                 --old = the current City through the same probe (A/B)
#   godot --headless --path <project> -s city2_colliders.gd -- [district]   K1–K5: roofs/walls/kerbs where the real data says, determinism
# ── added 11-01 (CITY v3: real cities north of LUMEN + the teleport hub + the kit; branch city2-1031 — not in regress) ──
#   vr.sh mp teleport             THE TELEPORT HUB (destinations.gd): server decides every hop — off-pad / wrong pad / cooldown
#                                 refused, land in Midtown's slot on the ground by its return pad, Tester sees it + lands ≥ 1.2 m
#                                 away, home to the hub, the server built the cities at start + clients on arrival (~3 min)
#   CITYPERF_SET=lumen,midtown,dubai,tokyo,chicago IRIS_CITY2=<ids,..> vr.sh xr cityperf   the real cities' vantages in VR
#   (cities4 11-01) + CITYPERF_SET=…,interstate,subway; XR_TIMEOUT=secs lifts the 900 s cap of an xr suite (48 vantages ≈ 16 min)
# ── added 11-01 (CITIES v4, branch cities4-1101 — not in regress): thinner city fog, the interstate, the Row Line subway ──
#   vr.sh mp teleport             + TP9 Midtown's street LIFT → down on the subway platform, TP10 platform → hub (6 hub pads now)
#   godot --headless --path <project> -s <harness>/subway_checks.gd     THE ROW LINE S1–S6: real stations + bearings, curves
#                                 ≥ 150 m, growth zone untouched, timetable, collision-free over a period, a RIDER carried ≥ 150 m,
#                                 pads on the platforms, determinism (~60 s, no ports/lock)
#   godot --headless --path <project> -s <harness>/highway_checks.gd -- nj_turnpike_15e   THE INTERSTATE H1–H6 (decks, barriers,
#                                 clearance, grades, determinism, pad)
#   godot --path <project> res://scenes/subway_test.tscn -- --shots=DIR [--perf=F]   stills: platform + train, tunnel, in a car, lift
#   godot --path <project> res://scenes/highway_test.tscn -- --shots=DIR [--perf=F]  stills of the interchange
#   godot --path <project> res://scenes/city2_test.tscn -- --city2=ID --hitch[=sync|async]   the ARRIVAL HITCH (worst frame while a
#                                 district builds); --fog=D (the real cities use 0.0022) · --occ (occlusion culling) · --splits=2
#   godot --path <project> res://scenes/kit_test.tscn -- [--checks] [--shots=DIR --perf=F --day]   THE KIT: road pieces snap
#                                 (KIT1–2), prefab catalogue/fit/determinism (KIT3–5), road colliders (KIT6) + stills
#   godot --path <project> res://scenes/hub_test.tscn -- --desktop DIR    stills of the hub + Midtown's return pad (real world)
#   ★ trees (research/city3_trees/scripts/build_tree.py, Blender): ONE AT A TIME — a scan needs 2.6–10 GB (OOM 10-31)
# ── added 11-01 (SUBWAY v2, branch subway2-1101 — not in regress): 2 tracks + 2 trains, stairs + passages, real materials,
#    the CC-BY subway car, TEMPERED GLASS windows ──
#   godot --headless --path <project> -s <harness>/subway_checks.gd     + S1c track radii ≥ 110 m, S2b 2 trains halve the wait,
#                                 S3b the trains never meet (SAT ≥ 0.3 m), S3c doors only on the platform side, S7 a walker
#                                 goes street → passage → platform and back at every station, S8 Midtown's sidewalk is cut
#                                 open at the stair (+ railings), S9 tempered glass (punch/props hold, ordinary pane breaks,
#                                 extreme hit breaks + respawn) (~2.5 min, no ports/lock)
#   vr.sh test tempered           real props THROWN at a held train's window through Impacts → Breaks: plate / mic hold, a glass
#                                 beaker breaks on it, an ordinary pane breaks, a 7 kg steel ball at 15 m/s breaks it (~1.5 min)
#   CITYPERF_SET=subway …         the v2 vantages (+ stairs from the street, the passage); subway_v1 = the cities4 ones (main)
#   godot --path <project> res://scenes/subway_test.tscn -- --shots=DIR   + concrete_close, both_trains, window_view, stairs_street,
#                                 stairs_down, passage, platform_stair
# ── added 11-01 (LUMEN "younger cyberpunk": districts dressed, sky lanes + flying cars, lights follow the day; branch lumen-1101) ──
#   vr.sh test city_big           + CB13 SKY LANES: ≤ 8 flying cars, lanes planned clear, a sphere sweep (r 3 m) along every lane
#                                 hits no collider, poses = f(clock), pad cars park ON their solid pads
#   lumenshots.sh OUTDIR [spots]  Lumen stills (shot.gd lumen_*: street / swing / rooftop+pad / car / market / night / noon /
#                                 dusk) on Xvfb :79 → OUTDIR/sheet.jpg ≤ 900 px (VR_PROJECT=<worktree>)
#   city_lights (project.godot shader global, set by daynight.gd): every window/neon/holo shader dims by day — 0 noon … 1 night
# ── added 11-01 (FLYING CARS: 7 different CC-BY models on a pad-to-pad network, web-able; branch flycars-1101) ──
#   vr.sh test city_big           CB13 THE PAD NETWORK: 7 cars / 7 models / 6–8 pads, a r 3 m sphere sweep along every leg hits
#                                 nothing, poses = f(clock), every car parks ON each pad deck for its 20 s dwell, every leg lands
#                                 on a DIFFERENT pad, no pad double-booked + cars ≥ 8 m apart over a whole lap;
#                                 CB14 WEBBING A FLYING CAR: two rides (3 s / 1.2 s before lift-off) — holds 14 s, never snaps,
#                                 the car untouched on its clock path, the anchor rides it, I'm carried, no jump / crazy speed
#   vr.sh mp flycarmp             a client webs a PARKED car on the REAL clock + rides it 16 s: Tester draws the anchor on the
#                                 rider's own anchor path (the server accepted "car:K" against ITS clock pose); a forged stick on
#                                 a far car is refused (~2 min; in mp all)
#   lumenshots.sh OUTDIR flycar_skyliner,…,flycar_davis,flycar_landing,flycar_skyline,flycar_webbed   the flying-car stills
#   world_objects/flycars/build_flycars.py (Blender, ONE job): the 7 models → project/props/flycars (near PBR + far vcol)
#   Layers.SKY_CAR (L25): flying cars — web rays + props hit them, people's bodies pass through (ride the strand, not the hull)
# ── added 10-30 (Zeke 10-29 01:45 headset bugs) ──
#   vr.sh xr remount              HEADSET OFF → ON: standing height + view restored after a re-mount (floor came back 30 cm off,
#                                 recentre while in his hands, a tracking jump), a real squat stays a squat, sitting left alone,
#                                 Settings "I'm standing" re-baselines (~2 min; in regress)
#   vr.sh xr calib                the guided body calibration (height now = eyes above the REAL floor; in regress)
#   vr.sh xr webground            WEB ON THE GROUND (temple / old city / big city): sticks on the floor even with the hand at or
#                                 under it, slack drawn on the floor not through it, let go = gone, a grip at the floor catches
#                                 nothing (~3 min; in regress)
#   vr.sh xr palmgrab             PHYSICS HAND ON THE VISIBLE PALM (10-30, "grab 4 in beside the cube"): grab point + collision
#                                 hand ON the palm you see (< 2 cm), a ball 4.4 in off NOT grabbed, a ball on the palm grabbed + held
#                                 flush — under TWO aim-pose models (aim on the grip; XR Tools' Touch table via REMOTE_AIM_OFS) (~2 min)
# ── added 10-30 (Zeke 10-29 city: follow me + hear me far away) ──
#   vr.sh mp follow               MY FOLLOW MODE: a puppet player flies a web-swing route through the old city core (walk,
#                                 12–16 m/s swing, a 90° corner, a 30 m/s fling round a tower block with my sight OFF, stop);
#                                 gap kept, thruster lit (seen by the other player), never through a building, no warping,
#                                 holds when he stops, off/nobody (~75 s; in mp all)
#   vr.sh mp comm                 MY IN-EAR COMM: a listener client measures my tone at 3–60 m — the same near (no double
#                                 voice), silent far with it off, −14 dB non-spatial far with it on, no falloff, smooth switch,
#                                 volume setting, my roster (~2 min; in mp all)
#   VR_PROJECT=<worktree> [VR_HARNESS=<harness worktree>] vr.sh …   run any suite / regress against a git worktree
# ── added 10-31 (security audit M2/M3/L1/L2/L3 — harden-1031) ──
#   vr.sh mp authgate             JOIN = THE ENGINE'S AUTH STEP: 20 cycling half-open connections never authenticate yet a real
#                                 client joins; each is dropped ≤ 4 s; a no-auth client's RPCs never reach a handler (in mp all)
#   vr.sh mp revoke               --make-invite refuses hostile names + prints 4 chars of the key; one session per invite;
#                                 a bad key is told why; --revoke-invite drops the live session in ≤ 1.5 s (in mp all)
#   vr.sh mp own                  grief guards: builds belong to their maker (host overrides), host takes over the DJ decks,
#                                 a prop grab from > 6 m is refused (in mp all)
#   vr.sh ct [nft]                deploy_temple_server.sh name guard (also in `unit`); `nft` = ct/nft_temple_limits.nft proven
#                                 in a throwaway netns (sudo; not in regress)
# ── added 10-30 (Zeke 10-29 small fixes) ──
#   vr.sh xr wristfit             WATCH-MENU HIT AREAS: the poke point = the fingertip you see (≤ 1 cm), the visible fingertip on
#                                 every button (centre + ¼ in from each edge) presses exactly it, ¼ outside presses nothing,
#                                 laser hover drawn lit — real Touch aim offset AND aim == grip (~6 min; in regress)
#   vr.sh unit                    + unit/avatar_parity_unit.gd (my body = what others see, bone by bone) + avatar_body E1–E6
#                                 (camera at the avatar's real eyes)
# ── added 10-31 (Zeke + Vale field-test spec pass, branch valespec-1031) ──
#   vr.sh xr A B C                several xr suites in one call (was: only the first ran)
#   vr.sh xr tablecling           a grip that misses a thing on a table doesn't cling + MANTLE you onto it (in regress)
#   vr.sh xr ripplestill          stills of a splash by the tub wall → /tmp/iris_ripple_*.png (informational, not in regress)
#   vr.sh mp slimeback            slime/putty don't teleport back after a carry + hand-back (in mp all)
# ── added 10-31 (vrbugs-1031: Zeke's remaining open-list bugs) ──
#   vr.sh xr heavy                TOO HEAVY TO LIFT ≠ CAN'T GRAB: the 139 kg boulder stays gripped, rests on the floor, won't lift
#   vr.sh test chest              the chest's IRON straps clang + refuse a blade; its oak still takes one (in test all)
#   vr.sh mp eyeclear             my free top/bottom cables stay out of my eye's 110×70° view while I look down/nod/turn (in mp all)
#   vr.sh test pedtop             PROBE (not in regress): the REFILL pedestal top — ray map + controls + drops at rest (breaks flagged)
#   vr.sh xr quiver               a quiver draw holds the arrow by its NOCK, hanging into the quiver (in regress)
#   unit/voip_catchup_unit        a stalled voice stream catches up by dropping old audio, never by a pitch shift (vr.sh unit)
#   vr.sh test button             things ON a button: a beaker rests on the REFILL cap (not through) and its weight presses it (in test all)
#   + xr mirror/slap/run now in regress; unit/ripple_clip_unit + unit/fracture_unit (vr.sh unit)
# ── added 10-31 (client-1031: Zeke "the car looks unrendered", "no hitches/black headset while loading", "client fail-safes") ──
#   vr.sh client [N=3]            LOADING COVER A/B: N desktop boots on main's path (IRIS_SYNC_BUILD=1) vs the cover path — worst
#                                 frame / >50 / >100 ms / pipeline compiles in the first 10 s the world is on screen (client/boot_ab.sh)
#   vr.sh client xr [N=2]         the same in the SIMULATED HEADSET (client/xr_boot_ab.sh, Monado 72 Hz)
#   vr.sh mp reconnect            SERVER DROP: SIGKILL the server → noticed ≤ 9 s, player stays in the temple, rejoin ≤ 30 s after
#                                 it's back, roster resynced, the player told (in mp all)
#   + unit/quality_governor_unit (auto quality: hysteresis, floor, ladder, recovery) + unit/client_guard_unit (crash marker)
#   client/bootprobe.sh OUT.json  one boot + area tour with the frame/compile probe; client/carshots.sh DIR  the city car stills
# ── added 11-02 (HAND JOINT, branch handjoint-1102: the hold is a Jolt Generic6DOF spring joint; IRIS_HAND_JOINT=0 = the old law) ──
#   vr.sh xr throw                HOLD → SWING → THROW with real Touch input (sim clock): a light can leaves at 0.75–1.25 × the
#                                 hand's speed, a 9 kg crate lags the swing, a held can driven into the floor stays above it,
#                                 two hands lift the crate, a left → right hand-off never jumps (~45 s)
#   vr.sh probe probes/heldpair_squeeze.gd   JOINT=game = prop.gd's hand joint (main→branch: >5 mm 7.1 % → 0); probes/
#                                 handjoint_follow.gd (springs vs velocity motors under Godot-Jolt) + handjoint_swing.gd (9 kg swing)
#   IRIS_HJ_DEBUG=1               per-tick [hj] line in the game log (gap, speed, anchor speed, strength fraction λ)
# ── added 11-02 (BUG PASS 3, branch bugpass3-1102) ──
#   vr.sh xr hold                 H2 judged over EVERY frame of the squeeze-hold (arrival → +1.6 s; "H2 trace series" printed),
#                                 not one sample at +0.6 s; XRHOLD_DBG=1 (+XRHOLD_N) also prints who touches whom (contacts)
#   IRIS_HJ_PRESS_D=metres        prop.gd: while a held thing TOUCHES something its hand-joint anchor stays within this of it
#                                 (default 0.01; 0 = off, the handjoint-1102 behaviour)
#   FB_F4_AT=x,y,z FB_F4_V=m/s    fullbreak F4's flat throw start (bar frame; default 1.25,0.28,0.1 — clear of the REFILL pedestal)
#   mp/handshake S4               judged on MY sim clock (state "sim_t") vs Tester's playback clock ("people[].play_t")
#   unit/voip_catchup_unit V5     the MEDIAN lag of the last second (min/p50/p90/max + the old single instant printed)
#   xr touch                      H1 prints the first move: time, gap, how far, what I felt before it
# ── added 11-02 (BUG PASS 4, branch bugpass4-1102: the two-hand bow) ──
#   vr.sh xr bow2                 THE BOW IN BOTH HANDS: a second hand on the lower limb HOLDS it (B2), steady standing still (B3)
#                                 and on a moving boat-like RAFT (B4: probe "ride"), the limb hand lets go without a jump (B5), a hand
#                                 at the nock of a loaded bow DRAWS (B6), draw + loose (B7, launch speed), limb = hold / string = draw
#                                 on a loaded bow (B8), still two-handed after the ride (B9) (~2.5 min; in regress)
#   xr probe {"cmd":"track","prop":id,"secs":s}   every tick: a held prop vs LAST tick's hand target + hand frame (gap/angle/wander/
#                                 jitter, free collision hands inside it, rig_stale) → one "track" mark; {"cmd":"ride",…} = the raft
# ── added 11-03 (night-1103: integration of client-load + vr-spatial, bug passes 5–9) ──
#   unit/boot_clean_unit          boot log clean: skipped cloth (no Jolt "no physics space"), robot-arm owner, XR Tools panel
#                                 ViewportTexture, Settings unset key, Net.self_id() disconnected (engine errors via OS.add_logger)
#   unit/throw_window_unit · unit/hj_mover_unit · unit/client_guard2_unit   throw estimator ≤ 0.1 s window; hand-joint moving-floor
#                                 state cleared on let go; LoadGate sees the cover before Net.world; watchdog prunes by time
#   bash client/build_order.sh    a player's async build: the pedestal is placed by the build, not on frame 1 (Xvfb :86, ~1 min)
#   xr/body X0b                   the visible hand follows the controller (late rig + stale palm sample froze the hands)
#   IRIS_REPO=<IRIS vr-spatial-1102 checkout> vr.sh mp hear   H5 needs that branch's vr_hear.py until it merges
# ── added 11-03 (friends-1103: the FRIEND INSTALLER + the first-launch SETUP WIZARD — installer/README.md) ──
#   vr.sh installer [BUILD_DIR]   VRIris-Setup.exe (NSIS, built headless here) from an exported Windows build (default ../build)
#                                 → installer_out/; the preset server = INSTALLER_JOIN or ~/.config/vr_iris/installer_join
#   vr.sh bundle NAME [--join H:P] [--wg-server PUB --wg-endpoint HOST[:PORT] | --wg x.conf]   a friend's PRIVATE invite
#                                 bundle (NAME.irisinvite: key + server + optional WireGuard tunnel; with --wg-server the friend's
#                                 keys are made by the installer on their PC, join defaults to the temple inside the tunnel)
#                                 from `deploy_temple_server.sh invite NAME` → /tmp/temple_invites/<name>/
#   vr.sh installer test [SETUP.exe]   END TO END on win101 like a friend (a throwaway Windows user profile dir): silent bad-key
#                                 / bad-bundle refusals, install, desktop + Start menu shortcuts, invite.txt/join.txt, uninstall
#                                 entry, the GUI pages (stills), the game's first start → the setup wizard → joined a test server
#                                 here under the picked name; WIN_WG=1 also the WireGuard stage (a throwaway tunnel, removed)
#   vr.sh setupflat               the wizard on the DESKTOP, a fresh friend under Xvfb: opens after the cover, the join waits,
#                                 every page, the server shows the picked name, 2nd start no wizard, Skip setup (~6 min)
#   vr.sh xr setup                the wizard IN VR (laser + trigger + the VR keyboard): opens by itself in front of me, name /
#                                 avatar / Measure / comfort / controls / Finish, Run setup again + Skip, buttons never move (~3 min)
#   vr.sh unit                    + unit/setup_unit.gd: the wizard's state machine, name + invite-key checks, the server's
#                                 display-name rule, first-launch bookkeeping, the controls sheet vs the code, the UI headless
#   in game: a fresh install opens the wizard once (exported builds; IRIS_SETUP=1 forces, =0 never); Settings ▸ You ▸ Run setup again
# friends2-1103 (keys made on the friend's PC, install pitfalls, GPU/CPU presets across vendors, release/README.md):
#   vr.sh installer test          + I0b the tunnel address rule PowerShell = installer/wg_addr.py; WIN_WG=1 + I7: a format-2
#                                 bundle → keypair made on the VM, conf/address/peer, the desktop code = its public key, Setup
#                                 again keeps it, the game says "waiting for Zeke to approve your key", the GUI code page + Copy
#   vr.sh unit                    + unit/tunnel_unit.gd (tunnel.txt → the approval wording); gpu_profile_unit V1–V4 (NVIDIA /
#                                 AMD / Intel, laptops, iGPUs, old cards) + C1–C7 (CPU threads / RAM caps, below-minimum, tips)
#   CLIENTSMOKE_ARGS="--perfstats --smoke-hold=45" vr.sh clientsmoke   [gpu] CPU/RAM + [perf] lines in run*.txt (README specs)
# ── added 11-03 (desktop-1103: Zeke's first friend-style desktop run — no mouse look, Esc, tiny menu, window mode) ──
#   vr.sh deskflat                DESKTOP CONTROLS with the REAL mouse + keyboard (xdotool into the game window under Xvfb, a
#                                 fresh install through the wizard): D1 mouse captured after the wizard, D2/D3 mouse motion turns
#                                 the view (every event reaches the game — the crosshair ate them all since 10-23), D4/D5 Esc/Tab
#                                 menu, D6/D13 arrow-key turning smooth + snap, D7/D12 menu size at 1366×768 + 1920×1080, D8/D11/
#                                 D15 Settings ▸ Graphics ▸ Window mode clicked (live, saved, applied at start), D9 F + click,
#                                 D10/D14 alt-tab with W + V held (~4 min). IRIS_FLAT_TRACE=1 = player_flat's [flat] trace lines
#   vr.sh unit                    + unit/desktop_unit.gd (window-mode migration, menu scale, sheet = code, the real flat player:
#                                 centre-of-screen motion turns, a screen-covering Control can't eat it, Esc, focus-out)
#   vr.sh setupflat               + SF7 every wizard page says the join waits for it (unit/setup_unit U17/U18: flat + VR)
# ── added 11-04 (bugpass-1104: installer + desktop + general bug passes) ──
#   vr.sh version next|check V|tag [BUILD]|taken   THE VERSION (installer/version.py): YY.M.D.N = export date + build counter;
#                                 `vr.sh deploy` stamps it into the .pck (project/build_version.txt, git-ignored) + build/version.txt;
#                                 the installer reads it back OUT of the pck and refuses a version that's already a release tag;
#                                 the release tag = `vr.sh version tag ../build` (v + it). In game: Settings title row, F9, "[version]"
# ── added 11-04 (bootspam-1104: 228 "tree_entered … callable: ''" ERRORs every server boot — RigidBody3D.contact_monitor vs
#    godot#95512 in the release templates; props now report contacts without it, impacts.gd reporting()/touching()) ──
#   vr.sh bootclean [BUILD_DIR] [N=3]   THE EXPORT boots clean: LinuxServer export (of $VR_PROJECT unless BUILD_DIR) as the
#                                 server + the same template as a headless desktop client joined to it, N× → ANY "ERROR:" line
#                                 fails (allowlist client/boot_allow.txt, each with its reason; empty). Private port 7863,
#                                 own user dirs (~5 min for 3). In regress (N=1) + a deploy gate (N=1 on build_server)
#   vr.sh unit                    + boot_clean_unit C6: no script sets contact_monitor; touching() = get_colliding_bodies()
# ── added 11-04 (srvexport-1104: LinuxServer = a DEDICATED SERVER export — textures are placeholders, meshes kept) ──
#   vr.sh bootclean               + BCS: client/server_strip_check.gd on the pack — every image texture a sized placeholder, NO
#                                 PlaceholderMesh (the server builds colliders from meshes) + the client logs "[voice] ready"
#   MP_SERVER_BUILD=<export dir> vr.sh mp …   the MP server = that EXPORT (as the temple runs it), bots stay on $VR_PROJECT
#   bash client/server_mem.sh BUILD_DIR [N=2] [SETTLE=60]   boot time + server/bot RSS of an export (11-04: 1147 → 447 MB)
#   godot --headless --main-pack BUILD/VRIrisServer.pck -s client/server_strip_check.gd -- [--expect-stripped]
#                                 [--world --server --port=P]   mesh/face + live-world collider FINGERPRINTS (compare 2 builds)
# ── added 11-04 (perf-1104: OPT-IN performance reports — Zeke 11-03 "their PC, their choice") ──
#   vr.sh perfmp                  a private test server (port 7871, own user dirs) + 3 headless clients at once: the one that
#                                 said YES lands ONE whitelisted line in the server's perf_reports.jsonl, NO + a fresh install
#                                 (default) send nothing (~1.5 min; no shared ports)
#   vr.sh unit                    + unit/perf_report_unit.gd (consent default no, nothing sent when no, key whitelist, server
#                                 one-per-session / per-invite / per-day + size cap, rotation, crash/hang flag, Settings toggle),
#                                 tools/perf_table.py --selftest, installer/test/invite_page.py (the invite page says where the
#                                 file comes from, Browse prominent)
#   python3 tools/perf_table.py perf_reports.jsonl [perf_reports.1.jsonl]   "how it runs on what" (GPU × preset) markdown
# ── added 11-04 (invitepage-1104: the invite page names no one — "the person who invited you" — and offers an invite in Downloads) ──
#   vr.sh installer test          + I4e/I4f an .irisinvite in the friend's Downloads folder (Setup elsewhere, nothing installed) is
#                                 OFFERED ("Found NAME.irisinvite in your Downloads folder — use it?" + Use it; a newer broken one is
#                                 skipped) and Use it fills the key. WIN_ONLY=dl runs just that (~1 min). installer/test/invite_page.py IP6/IP7
#   in game: setup wizard ▸ Sharing (Yes pre-picked on the first ask — Zeke 11-04) · Settings ▸ Online ▸ Share performance info · server: user://perf_reports.jsonl
# ── added 11-04 (players-1104: player counters, Zeke 11-03) ──
#   vr.sh players [--json]        READ-ONLY counts: invites (names/admin/revoked + last seen from the temple journal), approved
#                                 WireGuard peers on wg-gate (names, last handshake, up now), who is online now (welcome − left
#                                 since vr-temple started; bots apart). Downloads = BLOCKED stub (no GitHub token). Never prints
#                                 codes/keys/IPs. JSON → ~/IRIS/state/vr_temple/players.json (PLAYERS_OUT=…). `players selftest`
# Lives in /data/projects/vr_iris/harness; /tmp/iris_phys is a SYMLINK to it (recreated here if a reboot wiped /tmp).
H=${VR_HARNESS:-/data/projects/vr_iris/harness}   # (10-30) VR_HARNESS=<a harness worktree>
SELF=$(readlink -f "$0")   # (10-28) never a bare "$0": `bash vr.sh` in-dir made "$0" resolve via PATH to the INSTALLED copy
export IRIS_HEARD_PATH=${IRIS_HEARD_PATH:-/tmp/iris_test_heard.jsonl}   # (10-26) test bots' gesture matches must never wake the REAL me
P=${VR_PROJECT:-/data/projects/vr_iris/project}; export VR_PROJECT=$P   # (10-30) VR_PROJECT=<a worktree> runs every suite against it
G=$HOME/.local/bin/godot
[ -e /tmp/iris_phys ] || ln -s $H /tmp/iris_phys
[ -e /tmp/iris_vr_music ] || ln -s $H/assets /tmp/iris_vr_music      # test music (kick128.wav, sections.wav) for the DJ/director suites
cd $H

RUN=$H/run; mkdir -p $RUN/raw
KNOWN=$H/known_flakes.txt
OFFLINE_ALL="breaktest impact lanes aero inertia joints fields dummy rope push grips cloth physdbg mugs settle rolltest relics training playcorner bee round3a round3b powers webglue irisgun voice_unit pa_range fullbreak embedded pierce bowphys mech water float2 stations textile shapes magnets city_big button chest"
MP_ALL="m breakmp mugmp carry claim bowsync soak relicsmp beemp round3mp hear webmp gluemp gunmp handshake micvad gesteach stationsmp follow comm authgate revoke own slimeback eyeclear reconnect flycarmp hearwhere"
REGRESS_XR="body mech hold menu web remount calib webground palmgrab wristfit mirror slap run tablecling touch heavy quiver throw bow2"   # (10-31 valespec: + the spec suites that weren't in regress — xr/slap broke unseen 10-30)
# FAIL lines → " (known)" appended when (suite, check-id) is in known_flakes.txt. $1 = suite name as summary() prints it.
known_mark() { awk -v S="$1" -v K="$KNOWN" 'BEGIN{while((getline l<K)>0){sub(/#.*/,"",l); n=split(l,a," "); if(n>=2) k[a[1]" "a[2]]=1}}
  /^FAIL /{ if((S" "$2) in k) $0=$0" (known)" } {print}'; }
summary() {   # $1 = name, $2 = output → one line + the FAIL lines (raw output kept in run/raw/ for `vr.sh flaky`)
  local p f; p=$(grep -c '^PASS' <<<"$2"); f=$(grep -c '^FAIL' <<<"$2")
  printf '%s\n' "$2" > "$RUN/raw/${1//\//_}.txt"
  if grep -q 'Traceback' <<<"$2"; then echo "✗ $1: CRASHED"; grep -A3 Traceback <<<"$2" | tail -3
  elif [ "$p$f" = "00" ]; then echo "· $1: (no PASS/FAIL lines — informational)"; tail -2 <<<"$2"
  else echo "$([ $f = 0 ] && echo ✓ || echo ✗) $1: $p pass, $f fail"; grep '^FAIL' <<<"$2" | known_mark "$1"; fi
}
alive() { [ -n "$1" ] && kill -0 "$1" 2>/dev/null; }
bgpid() { local p; p=$(cat $RUN/bg.pid 2>/dev/null); alive "$p" && echo "$p"; }
# other vr.sh processes running a suite (argv = bash …/vr.sh CMD — wrapper shells that merely MENTION vr.sh don't count)
suite_procs() { local pid a; for pid in $(pgrep -f 'vr\.sh' 2>/dev/null); do [ "$pid" = $$ ] && continue
    mapfile -t a < <(tr '\0' '\n' 2>/dev/null < /proc/$pid/cmdline || true) 2>/dev/null
    [ "${a[1]##*/}" = vr.sh ] && [[ " regress test mp xr unit ct flaky _bgrun " == *" ${a[2]:-} "* ]] && echo "$pid:${a[2]}"; done; }
export VR_SUITE_OWNER=${VR_SUITE_OWNER:-$$}   # (10-30) every vr.sh this one starts (sub-calls, bg children) shares it
guard() {   # refuse a suite while a DETACHED run owns the bot ports (its own children set VR_BG=1)
  # (10-30) …or while ANY other vr.sh suite is running — another harness worktree too (two helpers in parallel share the
  # ports 7795/7801/Monado: a `test` booting its bot killed the other's `flaky mp/follow` bot). Ours carry VR_SUITE_OWNER.
  local q own anc=" " x=$$; while [ -n "$x" ] && [ "$x" -gt 1 ]; do anc+="$x "; x=$(sed 's/.*) //' /proc/$x/stat 2>/dev/null | awk '{print $2}'); done
  for q in $(suite_procs); do
    [[ "$anc" == *" ${q%%:*} "* ]] && continue                      # my own parent (flaky / regress → its sub-calls): environ
                                                                     # shows exec-time env only, so it can't carry the marker
    [ -r /proc/${q%%:*}/environ ] || continue                       # (gone already: a short-lived sub-call)
    own=$(tr '\0' '\n' < /proc/${q%%:*}/environ 2>/dev/null | sed -n 's/^VR_SUITE_OWNER=//p')
    [ -d /proc/${q%%:*} ] || continue
    [ "$own" = "$VR_SUITE_OWNER" ] || { echo "✗ another vr.sh suite is running (pid ${q%%:*}: ${q#*:} — $(readlink -f /proc/${q%%:*}/cwd 2>/dev/null)) — wait for it"; exit 1; }
  done
  [ "$VR_BG" = 1 ] && return 0; local p; p=$(bgpid) || return 0
  echo "✗ a background run is active (pid $p) — \`vr.sh status\` / \`vr.sh wait\`"; exit 1; }
hms() { local t=$1; [ $t -ge 3600 ] && printf '%dh%02dm' $((t/3600)) $((t%3600/60)) || printf '%dm%02ds' $((t/60)) $((t%60)); }
est_total() {   # suites a command will summarise (for "done/total")
  local c=$1; shift; local n=$*
  case $c in
    regress) echo $(( $(wc -w <<<"$OFFLINE_ALL") + $(wc -w <<<"$MP_ALL") + $(ls $H/unit/*.gd | wc -l) + 5 + $(wc -w <<<"$REGRESS_XR") )) ;;
    test) [ "$n" = all ] && wc -w <<<"$OFFLINE_ALL" || wc -w <<<"$n" ;;
    mp) [ "$n" = all ] && wc -w <<<"$MP_ALL" || wc -w <<<"$n" ;;
    unit) echo $(( $(ls $H/unit/*.gd | wc -l) + 3 )) ;;
    *) echo 1 ;;
  esac; }
newfails() { local a b; a=$(grep '^FAIL' "$1" | grep -vc '(known)$'); b=$(grep -c ': CRASHED$\|BOT FAILED TO BOOT' "$1"); echo $((a + b)); }
history_append() {   # $1 = finished regress log → run/history.tsv: date suite pass fail failing-checks
  awk -v D="$(date '+%Y-%m-%d %H:%M')" -v OFS='\t' '
    function flush(){ if(s!="") print D, s, p, f, c; s="" }
    /^(✓|✗) [^ ]+: [0-9]+ pass, [0-9]+ fail$/ { flush(); s=$2; sub(/:$/,"",s); p=$3; f=$5; c=""; next }
    /^✗ [^ ]+: (CRASHED|BOT FAILED TO BOOT)/ { flush(); s=$2; sub(/:$/,"",s); p="-"; f="CRASH"; c=""; flush(); next }
    /^FAIL / && s!="" { c=c (c==""?"":",") $2 ($0 ~ /\(known\)$/ ? "(k)" : ""); next }
    /^(✓|✗|·|#)/ { flush() }
    END{ flush() }' "$1" >> $RUN/history.tsv; }
status() {   # ≤6 lines about run/latest
  local L=$RUN/latest; [ -e $L ] || { echo "no runs yet (run/latest missing)"; return; }
  local hdr st pid cmd tot en rc now done state el
  hdr=$(head -1 $L); cmd=$(sed -n 's/.*cmd=\([^|]*\) |.*/\1/p' <<<"$hdr"); st=$(sed -n 's/.*start=\([0-9]*\).*/\1/p' <<<"$hdr")
  tot=$(sed -n 's/.*total=\([0-9]*\).*/\1/p' <<<"$hdr"); pid=$(sed -n 's/.*pid=\([0-9]*\).*/\1/p' <<<"$hdr")
  en=$(grep -m1 '^# END' $L); now=$(date +%s); done=$(grep -Ec '^(✓|✗|·) ' $L)
  if [ -n "$en" ]; then rc=$(sed -n 's/.*rc=\([0-9]*\).*/\1/p' <<<"$en"); el=$(( $(sed -n 's/.*end=\([0-9]*\).*/\1/p' <<<"$en") - st )); state="DONE rc=$rc"
  elif alive "$pid"; then el=$((now - st)); state="RUNNING pid $pid"
  else el=$((now - st)); state="DIED (no END line, pid $pid gone)"; fi
  echo "$state · $cmd · $(hms ${el:-0}) · suites $done/${tot:-?} · $(readlink $L | xargs basename)"
  [ -z "$en" ] && { local last; last=$(grep -E '^(✓|✗|·) ' $L | tail -1); [ -n "$last" ] && echo "last: ${last:0:120}"; }
  awk '/^✗ /{s=$2; sub(/:$/,"",s); if($0~/CRASHED|FAILED TO BOOT/){o[++n]=s" CRASH"} else {o[++n]=s; idx[s]=n}; next}
       /^(✓|·) /{s=""}
       /^FAIL /{ if(s!="" && s in idx){ o[idx[s]]=o[idx[s]]" "$2 ($0~/\(known\)$/?"(known)":"") } }
       END{ line=""; for(i=1;i<=n;i++){ line=line (line==""?"✗ ":" · ") o[i] } ; print line }' $L | grep -v '^$' | fold -w 160 | head -3
  echo "$([ -n "$en" ] && echo "NEW failures" || echo "NEW so far"): $(newfails $L)"; }

mpkill() { for pid in $(pgrep -x godot; pgrep -x VRIrisServer.x8); do tr '\0' ' ' < /proc/$pid/cmdline | grep -q "7801\|ctl-port=779" && kill $pid; done; true; }

case "$1" in
  cc) bash $H/cc.sh ;;
  parse) (cd $P && timeout 300 ~/.local/bin/godot --headless --path . res://tools/parse_all.tscn 2>&1 | grep -E "PARSE FAIL|parse_all\]|Parse Error") ;;   # every script compiles (10-26: --quit misses unbooted scripts)
  up) bash $H/run.sh ${2:-600} && echo "bot up on :7795" ;;
  kill) bash $H/kill.sh; mpkill; echo killed ;;
  test)
    guard; shift; names="$*"
    [ "$names" = all ] && names="$OFFLINE_ALL"
    for n in $names; do
      if ! grep -q "^# vr.sh: no-bot" $H/$n.py; then bash $H/run.sh 300 >/dev/null || { echo "✗ $n: BOT FAILED TO BOOT"; continue; }; fi
      summary $n "$(timeout 300 python3 $H/$n.py 2>&1)"; done; bash $H/kill.sh ;;
  mp)
    guard; shift; names="$*"
    [ "$names" = all ] && names="$MP_ALL"
    for n in $names; do bash $H/mp/up.sh 400 >/dev/null 2>&1; summary "mp/$n" "$(cd $H/mp && timeout 330 python3 $n.py 2>&1)"; done; mpkill ;;
  regress)
    [ "$2" = --bg ] && exec bash "$SELF" bg regress
    guard
    body() { bash "$SELF" cc | grep "CC "; bash "$SELF" test all; bash "$SELF" mp all; bash "$SELF" unit; bash "$SELF" perfmp; bash "$SELF" bootclean "" 1; for x in $REGRESS_XR; do bash "$SELF" xr $x; done; }
    if [ "$VR_BG" = 1 ]; then body; L=$VR_LOG     # detached: stdout IS the log; _bgrun writes header + END
    else L=$RUN/regress_$(date +%m%d_%H%M%S).log; ln -sfn "$L" $RUN/latest
      echo "# vr.sh cmd=regress | start=$(date +%s) | total=$(est_total regress) | pid=$$" > "$L"
      body 2>&1 | tee -a "$L"; echo "# END rc=0 end=$(date +%s)" >> "$L"; fi
    history_append "$L"; echo "NEW failures: $(newfails "$L")" ;;
  bg)
    shift; [ -n "$1" ] || { echo "usage: vr.sh bg regress|test N..|mp N..|xr N|unit"; exit 1; }
    p=$(bgpid) && { echo "✗ already running (pid $p): $(head -1 $RUN/latest | cut -c1-80)"; exit 1; }
    o=$(suite_procs | tr '\n' ' '); [ -n "$o" ] && { echo "✗ a suite is running in the foreground: $o"; exit 1; }
    L=$RUN/${1}_$(date +%m%d_%H%M%S).log
    echo "# vr.sh cmd=$* | start=$(date +%s) | total=$(est_total "$@") | pid=PENDING" > "$L"; ln -sfn "$L" $RUN/latest
    S=$RUN/snap_$$; mkdir -p $S; cp "$SELF" $S/vr.sh   # run a SNAPSHOT: bash reads scripts lazily, so editing vr.sh mid-run broke it
    setsid nohup bash $S/vr.sh _bgrun "$L" "$@" > /dev/null 2>&1 < /dev/null &
    for i in 1 2 3 4 5 6 7 8 9 10; do grep -q 'pid=[0-9]' "$L" && break; sleep 0.2; done
    echo "started: $* → $L ($(sed -n 's/.*\(pid=[0-9]*\).*/\1/p' "$L" | head -1)) — \`vr.sh status\` / \`vr.sh wait\`" ;;
  _bgrun)    # (internal) the detached body of `vr.sh bg`
    L=$2; shift 2; echo $$ > $RUN/bg.pid; sed -i "1s/pid=PENDING/pid=$$/" "$L"
    VR_BG=1 VR_LOG="$L" bash "$SELF" "$@" >> "$L" 2>&1; rc=$?
    echo "# END rc=$rc end=$(date +%s)" >> "$L"; rm -f $RUN/bg.pid; [[ $SELF == $RUN/snap_* ]] && rm -rf "$(dirname "$SELF")" ;;
  status) status ;;
  wait)
    max=${2:-3600}; t0=$(date +%s)
    while :; do pid=$(sed -n '1s/.*pid=\([0-9]*\).*/\1/p' $RUN/latest 2>/dev/null)
      grep -q '^# END' $RUN/latest 2>/dev/null && break; alive "$pid" || break
      [ $(( $(date +%s) - t0 )) -ge $max ] && { echo "(still running after ${max}s)"; break; }; sleep 5; done
    status ;;
  flaky)
    guard; s=${2:?usage: vr.sh flaky SUITE [N=5]}; N=${3:-5}; s=${s%.py}; b=${s##*/}
    if [ -f $H/xr/xr_$b.py ] && [[ $s != mp/* ]] && { [[ $s == xr/* ]] || [ ! -f $H/$b.py ]; }; then kind=xr; name=xr/$b
    elif [ -f $H/mp/$b.py ] && { [[ $s == mp/* ]] || [ ! -f $H/$b.py ]; }; then kind=mp; name=mp/$b
    elif [ -f $H/$b.py ]; then kind=test; name=$b
    else echo "✗ no suite '$s' (looked: $b.py, mp/$b.py, xr/xr_$b.py)"; exit 1; fi
    raw=$RUN/raw/${name//\//_}.txt; acc=$(mktemp); crash=0; rm -f "${raw%.txt}"_fail*.txt
    for i in $(seq 1 $N); do rm -f "$raw"; out=$(bash "$SELF" $kind $b 2>&1)
      grep -q 'CRASHED\|FAILED TO BOOT' <<<"$out" && crash=$((crash+1))
      [ -f "$raw" ] && grep -q '^FAIL' "$raw" && cp "$raw" "${raw%.txt}_fail$i.txt"     # (pass 5) a failing run's output is KEPT
      [ -f "$raw" ] && grep -E '^(PASS|FAIL) ' "$raw" | awk -v i=$i '{t=$0; sub(/^(PASS|FAIL) +/,"",t); id=$2; if(id !~ /[0-9]/) id=$2"/"$3; print i"\t"$1"\t"id"\t"substr(t,length(id)+2,70)}' >> "$acc"   # (10-30) xr/menu ids are "touch_steamvr M1": keep both
      l=$(grep -Em1 '^(✓|✗|·) ' <<<"$out"); printf '%s' "${l%% *}"; done; echo " ($name ×$N)"
    # a check printed more than once in a run (xr X0) counts ONCE for that run: it passes only if every copy passed
    awk -F'\t' -v N=$N -v C=$crash '{ if(!($3 in seen)){seen[$3]=1; ord[++n]=$3; txt[$3]=$4} r[$1 SUBSEP $3]=1; if($2!="PASS") bad[$1 SUBSEP $3]=1 }
      END{ for(rk in r) if(!(rk in bad)){ split(rk, q, SUBSEP); p[q[2]]++ }
           ok=0; for(i=1;i<=n;i++){ k=ord[i]; if(p[k]+0==N) ok++; else printf "  %-6s %d/%d  %s\n", k, p[k]+0, N, txt[k] }
           printf "%d/%d checks passed every run%s\n", ok, n, (C? sprintf(" · %d run(s) CRASHED/no boot", C) : "") }' "$acc"
    rm -f "$acc" ;;
  history)
    s=${2:?usage: vr.sh history SUITE}; [ -f $RUN/history.tsv ] || { echo "no history yet"; exit 0; }
    awk -F'\t' -v S="$s" '$2==S || $2=="mp/"S || $2=="xr/"S || $2=="unit/"S' $RUN/history.tsv | tail -10 |
      awk -F'\t' '{printf "%s  %-16s %3s pass %5s fail  %s\n", $1, $2, $3, $4, substr($5,1,80)}' ;;
  safe)   # deploy pre-check — read-only
    bad=0
    r=$(python3 - <<'PY' 2>&1
import socket, json
try:
    s = socket.create_connection(('127.0.0.1', 7790), timeout=6); f = s.makefile()
    s.sendall(b'{"cmd":"state"}\n'); st = json.loads(f.readline())
    s.sendall(b'{"cmd":"power"}\n'); pw = json.loads(f.readline())   # read-only: lists EVERY remote, not just the ones I can see
    if not st.get("online"): print("BAD my bot is not online on the temple — roster unknown")
    else:
        names = sorted(n for n in pw.get("people", {}) if n != "Iris")
        print(("BAD %d player(s) in the temple: %s" % (len(names), ", ".join(names))) if names else "OK temple: nobody else connected")
except Exception as e:
    print("BAD can't ask my bot on :7790 (%s) — roster unknown" % type(e).__name__)
PY
)
    [[ $r == OK* ]] && echo "✓ ${r#OK }" || { echo "✗ ${r#BAD }"; bad=1; }
    t=$(timeout 20 ssh -o BatchMode=yes -o ConnectTimeout=8 tower 'tasklist /FI "IMAGENAME eq VRIris.exe"' 2>&1)
    if grep -q 'VRIris.exe' <<<"$t"; then echo "✗ tower: VRIris.exe is RUNNING (someone is playing)"; bad=1
    elif grep -q 'No tasks' <<<"$t"; then echo "✓ tower: VRIris.exe not running"
    else echo "✗ tower: can't check ($(tail -1 <<<"$t" | cut -c1-60))"; bad=1; fi
    p=$(bgpid); o=$(suite_procs | tr '\n' ' ')
    if [ -n "$p$o" ]; then echo "✗ local: suite run active (${p:+bg pid $p }$o)"; bad=1; else echo "✓ local: no regress/suite running"; fi
    exit $bad ;;
  clientsmoke)   # (11-02 client-watchdog-1102) the exported client, like a player, ×CLIENTSMOKE_RUNS — client/clientsmoke.sh
    summary client/smoke "$(bash $H/client/clientsmoke.sh ${2:-} 2>&1 | tee $RUN/clientsmoke_last.txt)"
    grep -q '^FAIL' $RUN/clientsmoke_last.txt && { grep -v '^PASS\|^FAIL' $RUN/clientsmoke_last.txt | head -60; exit 1; } ; true ;;
  clienthang) bash $H/client/clienthang.sh ${2:-tower} ${3:-} ;;   # (11-02) dump + name the stacks of a frozen running client
  installer)   # (11-03 friends-1103) the friend installer: build it, or `installer test` = end to end on win101
    if [ "${2:-}" = test ]; then summary installer/win101 "$(bash $H/installer/test_win101.sh ${3:-} 2>&1 | tee $RUN/installer_test_last.txt)"
    else bash $H/installer/build_installer.sh ${2:-}; fi ;;
  bundle) shift; bash $H/installer/make_bundle.sh "$@" ;;
  version) shift; python3 -I $H/installer/version.py "$@" ;;   # (bugpass-1104) next | stamp P | check V | tag BUILD | taken
  players) shift; python3 -I $H/client/players.py "$@" ;;   # (players-1104) read-only counters — client/players.py
  perfmp) summary client/perfmp "$(bash $H/client/perfmp.sh 2>&1 | grep -v '^Terminated' | tee $RUN/perfmp_last.txt)" ;;   # (perf-1104) private port 7871
  setupflat) guard; summary client/setupflat "$(bash $H/client/setupflat.sh 2>&1 | tee $RUN/setupflat_last.txt)" ;;
  deskflat) guard; summary client/deskflat "$(bash $H/client/deskflat.sh 2>&1 | tee $RUN/deskflat_last.txt)" ;;   # (desktop-1103)
  client)   # (10-31 client-1031) the loading cover A/B (desktop, or `client xr` in the simulated headset)
    guard
    if [ "$2" = xr ]; then summary client/xr_boot "$(VR_HARNESS=$H bash $H/client/xr_boot_ab.sh ${3:-2} 2>&1)"
    else summary client/boot "$(bash $H/client/boot_ab.sh ${2:-3} 2>&1)"; fi ;;
  bootclean) guard; summary client/boot_clean "$(bash $H/client/boot_clean.sh "${2:-}" ${3:-3} 2>&1 | tee $RUN/boot_clean_last.txt)" ;;   # (bootspam-1104)
  unit)
    guard; for f in $H/unit/*.gd; do summary "unit/$(basename $f .gd)" "$(cd $P && timeout 200 $G --headless --path . -s $f 2>&1)"; done
    summary "ct/deploy_names" "$(timeout 60 bash $H/ct/test_deploy_names.sh 2>&1)"   # (10-31) the CT deploy script's name guard
    summary "tools/perf_table" "$(timeout 60 python3 -I $H/tools/perf_table.py --selftest 2>&1)"       # (perf-1104)
    summary "installer/invite_page" "$(timeout 60 python3 -I $H/installer/test/invite_page.py 2>&1)" ;;
  ct)    # (10-31) the CT-side tools: deploy script name guard (no CT needed) + `vr.sh ct nft` = the nftables limits in a netns (sudo)
    guard; summary "ct/deploy_names" "$(timeout 60 bash $H/ct/test_deploy_names.sh 2>&1)"
    [ "$2" = nft ] && summary "ct/nft_limits" "$(timeout 300 bash $H/ct/test_nft_limits.sh 2>&1)" ;;
  deploy)
    bash "$SELF" safe || { [ "$FORCE" = 1 ] && echo "⚠ FORCE=1 — deploying anyway" || { echo "deploy ABORTED (fix the ✗ above, or FORCE=1)"; exit 1; }; }
    bash $H/deploy_all.sh ;;
  probe)
    [ -f "$2" ] || { echo "usage: vr.sh probe file.gd  (extends SceneTree; quit() at the end)"; exit 1; }
    B=/tmp/godot_bare; mkdir -p $B
    printf 'config_version=5\n[physics]\n3d/physics_engine="Jolt Physics"\n[threading]\nworker_pool/max_threads=4\n' > $B/project.godot
    # (10-30) GAME_PHYS=1: the GAME's [physics] section (tick rate, Jolt slop + speculative distance) instead of Jolt defaults
    [ "$GAME_PHYS" = 1 ] && { printf 'config_version=5\n[threading]\nworker_pool/max_threads=4\n'; sed -n '/^\[physics\]/,/^\[/p' $P/project.godot | sed '$d'; } > $B/project.godot
    cp "$2" $B/_probe.gd; timeout ${3:-120} $G --headless --path $B -s _probe.gd 2>&1 | grep -v "^Godot Engine\|^$" ;;
  perf)
    bash $H/run.sh $(( ${2:-10} + 60 )) >/dev/null; sleep 8
    pid=$(pgrep -f "ctl-port=7795" | while read p; do [ "$(cat /proc/$p/comm)" = godot ] && echo $p; done | head -1)
    t1=$(awk '{print $14+$15}' /proc/$pid/stat); sleep ${2:-10}; t2=$(awk '{print $14+$15}' /proc/$pid/stat)
    echo "offline bot CPU: $(( (t2 - t1) / ${2:-10} ))% of one core"; bash $H/kill.sh ;;
  cmd) python3 -c "
import socket,json,sys
s=socket.create_connection(('127.0.0.1',7795),timeout=20); f=s.makefile()
s.sendall((sys.argv[1]+'\n').encode()); print(f.readline().strip())" "$2" ;;
  xr)
    # (10-31) several suites in one call: `vr.sh xr slap stand mirror` (it used to run only the FIRST name, silently)
    if [ $# -gt 2 ] && [ "$2" != down ] && [ "$2" != up ]; then shift; for x in "$@"; do bash "$SELF" xr "$x"; done; exit 0; fi
    [ "$2" = down ] || guard
    case "$2" in
      up) bash $H/xr/xr_up.sh ;;
      down) bash $H/xr/xr_down.sh; echo "xr down" ;;
      ik) summary xr/ik "$(timeout 600 python3 $H/xr/xr_ik.py 2>&1 | tee $H/xr/run/last_ik.txt)" ;;
      web) summary xr/web "$(timeout 1200 python3 $H/xr/xr_web.py 2>&1 | tee $H/xr/run/last_web.txt)" ;;
      touch) summary xr/touch "$(XRTOUCH_STRICT=1 XRTOUCH_TAG=${XRTOUCH_TAG:-run} timeout 900 python3 $H/xr/xr_iris_touch.py 2>&1 | tee $H/xr/run/last_touch.txt)" ;;
      *) if [ -f $H/xr/xr_$2.py ]; then summary xr/$2 "$(timeout ${XR_TIMEOUT:-900} python3 $H/xr/xr_$2.py 2>&1 | tee $H/xr/run/last_$2.txt)"; else summary xr/input "$(timeout 1200 python3 $H/xr/xr_input.py ${2:-all} 2>&1 | tee $H/xr/run/last_input.txt)"; fi ;;
    esac
    # (bug pass 2) a failing run's full log is KEPT (the next run overwrites last_*.txt — pass 1's one W16 flake was lost that way)
    lf=$H/xr/run/last_${2:-input}.txt; [ "$2" = "" ] || [ -f $H/xr/xr_$2.py ] || lf=$H/xr/run/last_input.txt
    [ -f "$lf" ] && grep -q '^FAIL' "$lf" && cp "$lf" "$H/xr/run/fail_$(basename $lf .txt | sed 's/^last_//')_$(date +%m%d_%H%M%S).txt" ;;
  *) sed -n '2,/^# Lives in/p' "$SELF" | sed '$d' ;;
esac
