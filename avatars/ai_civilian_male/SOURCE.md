# AI civilian (male) — avatar pack DK-D8-1 (player-wearable; NPC use later; lore: AI humanoids on Caelith + Verdai)
Made by Zeke with Meshy AI (meshy.ai), 2026-11-15 (Meshy_AI_StandardMaleAI3D_1115213512). 1.85 m tall as Meshy made it.
Converted by Iris (Blender 5.2, avatars9d-1127): staged collapse decimate to 32 k tris + high→low bake (albedo/normal/rough/metal
2048², WebP), our autorig (UniRig → Godot humanoid bone names), stance narrowed to 1.2× hip width + toes ≤ 8° out (restfix.py).
Hands: MITTEN (the autorig's ring finger curled 54–94° off its plane — avatar_hands H3; mitten.py folds the fingers into the hand).
Pipeline: IRIS branch npc-avatars-1115 scripts/server/npc_avatar/ + /data/projects/vr_iris/scratch_avatars9d/pipe.
Licence: Zeke's own Meshy model; depends on his Meshy plan (Meshy's free tier = CC BY 4.0, credit Meshy).
Eyes: LeftEye/RightEye bones measured on the head mesh (eyes.py; checked on renders) — the first-person camera's source.
