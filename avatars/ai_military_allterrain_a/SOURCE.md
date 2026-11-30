# AI military, all-terrain (A) — avatar pack DK-D8-1 (player-wearable; NPC use later; lore: AI humanoids on Caelith + Verdai)
Made by Zeke with Meshy AI (meshy.ai), 2026-11-15 (Meshy_AI_AllTerrainSpeedAImilitary3D_1115214322 (1)). 1.80 m tall as Meshy made it.
Converted by Iris (Blender 5.2, avatars9d-1127): staged collapse decimate to 32 k tris + high→low bake (albedo/normal/rough/metal
2048², WebP), our autorig (UniRig → Godot humanoid bone names), stance narrowed to 1.2× hip width + toes ≤ 8° out (restfix.py).
Hands: full finger bones (pass avatar_hands H1–H4).
Pipeline: IRIS branch npc-avatars-1115 scripts/server/npc_avatar/ + /data/projects/vr_iris/scratch_avatars9d/pipe.
Licence: Zeke's own Meshy model; depends on his Meshy plan (Meshy's free tier = CC BY 4.0, credit Meshy).
Eyes: LeftEye/RightEye bones measured on the head mesh (eyes.py; checked on renders) — the first-person camera's source. Head made RIGID: the autorig had weighted the helmet to the neck/chest.
