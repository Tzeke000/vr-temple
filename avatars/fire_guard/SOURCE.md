# LUMEN Fire Guard — avatar pack DK-D8-1 (player-wearable; NPC use later)
Made by Zeke with Meshy AI (meshy.ai), 2026-11-15 (LumenFireGuardRigged). Shoulder emblem: procedural (PIL), made by Iris 11-15 — no third-party art.
Converted by Iris (Blender 5.2): decimate + high→low bake, our autorig (UniRig); MITTEN hands (avatars9d: the autorig finger chains curled out of plane — avatar_hands H3, ring 17° off; fingers owed), Godot humanoid bone names, Meshy's garbled shoulder emblem
painted out under a rigid skinned patch decal. Pipeline: IRIS branch npc-avatars-1115 scripts/server/npc_avatar/ + avatars9d-1127.
Armpit fix (avatars9d): body weights from Meshy's own rig, finger weights from ours — side-torso drag with arms 80° forward 0.206 → 0.112 m p95 (scratch_avatars9d/pipe/armpit.py). 10.5k tris, 1.66 m.
Licence: Zeke's own Meshy model; depends on his Meshy plan (Meshy's free tier = CC BY 4.0, credit Meshy).
Stance: ankles narrowed to 1.2× hip width + toes ≤ 8° out (restfix.py; the Meshy A-stance stood the feet 0.47–0.63 m apart, 13–27° out).
Eyes: LeftEye/RightEye bones measured on the head mesh (eyes.py; checked on renders) — the first-person camera's source.
