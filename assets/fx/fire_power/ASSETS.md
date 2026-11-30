# Fire-power flipbooks (fire-1112 look pass, list: VR-241)

All three sheets come from **Unity Labs "Free VFX image sequences & flipbooks"** (Houdini fluid sims), released under
**CC0 1.0** (public domain dedication, https://creativecommons.org/publicdomain/zero/1.0/; no attribution required —
credited anyway). Announcement + licence: https://unity.com/blog/engine-platform/free-vfx-image-sequences-flipbooks
Downloaded 2026-11-12 (TGA from the zips; EXR not used). Licence checked on the page before download.

| file | source zip | changes |
|---|---|---|
| `fireball_8x8.png` | https://unity3d.com/files/labs/downloads/vfx/assets01/FireBall02/FireBall02-flipbooks.zip (`FireBall02_8x8.tga`, 1024², 64 frames) | TGA → PNG, unchanged pixels |
| `flame_16x4.png` | https://unity3d.com/files/labs/downloads/vfx/assets01/Flame02/Flame02-flipbooks.zip (`Flame02_16x4.tga`, 2048×1024, 64 frames) | halved to 1024×512, RGB premultiplied by alpha (for additive blending), alpha dropped |
| `explosion_5x5.png` | https://unity3d.com/files/labs/downloads/vfx/assets01/Explosion01/Explosion01-flipbooks.zip (`Explosion01_5x5.tga`, 1024², 25 frames) | TGA → PNG, unchanged pixels |

Imported VRAM-compressed with mipmaps. Used by `scripts/fire_power_fx.gd` through `scripts/fire_flipbook_*.gdshader`.
