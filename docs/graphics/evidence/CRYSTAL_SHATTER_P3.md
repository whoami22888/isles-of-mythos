# Crystal shatter VFX: capture record (Phase 2 / P3)

- Code: `feat/retention` @ 4bd8fea4, plus the capture-pose timer moved to 1.2 s (committed with this record). Godot 4.7.2, Mobile renderer, Vulkan (lavapipe) under xvfb, 1280x720.
- Capture (engine frames), from `client-godot/`: `FIXED=24 SETTLE=2 SEQ=72:1 shoot.sh crystal_shatter p3c`. Pose `crystal_shatter` frames the wreck chest and calls `crystal.choose("shatter")` 1.2 s in. `--fixed-fps 24` keeps clip time equal to game time.
- Encode: `ffmpeg -framerate 24 -i %04d.png -c:v libx264 -pix_fmt yuv420p -crf 20` -> 72 frames, 3.0 s.

| File | SHA-256 |
| --- | --- |
| `crystal-shatter-p3.mp4` | `3e505d0b7f4f8f5d56a518d1b3c4cd528031ba93f0300c8a205c34449f17abfe` |
| `crystal-shatter-reference-compare.jpg` | `c914dc58b1cd6544a93cc4468492c2f90216b0d3ced480de8d71a4aa6abd2cf7` |
| reference `graphics-references/cinematic-quality-floor-2026-10-17.mp4` | `713cd6e90c6f7d589a06eb3bd4b9b2d5ebeb9c0ff711b5de527a68460dfbcb05` |

Side-by-side: reference at 2.5 s / 8.0 s (left) vs our frame 2 (before) / frame 32 (burst) (right).

## Verdict: FAIL against the cinematic floor

The shatter reads at gameplay scale: the objective advances, the subtitle plays, and a short violet
shard burst leaves the chest. It is a small CPU particle puff with no light flash, no glow (by design:
no glowing highlights on scavengeable objects) and no camera beat, far below the reference's fire-lit
smoke and debris. It is gameplay feedback only; this record does not claim cinematic parity.
