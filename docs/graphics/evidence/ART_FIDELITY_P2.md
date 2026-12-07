# Art fidelity pass (PR #361): real-render evidence

- **Date/time:** 2026-12-07 22:06 AEDT. **Owner:** Grok Bot (rebuild worktree).
- **Candidate commit:** `71c58a991432a52e98258d84d787f4364968357f` (branch `feat/art-fidelity`).
- **Renderer:** Godot 4.7.2-stable, Mobile renderer, Vulkan via lavapipe (software) under xvfb, 1280x720.
- **Scene / camera:** `res://gameplay/survival/survival_island.tscn`, capture pose `tp_beach`
  (third person, player at bay-local (1.0, 0, 0.6), yaw 1.4π, pitch -0.2), quality preset High.
- **Capture command:** `IOM_SURVIVAL_SETTLE=4 IOM_SURVIVAL_SEQ=72:1 IOM_SURVIVAL_POSE=tp_beach
  godot --rendering-driver vulkan --rendering-method mobile --path client-godot --script res://tests/render_survival.gd`,
  frames encoded with `ffmpeg -framerate 24 -c:v libx264 -pix_fmt yuv420p -crf 20`.

| Artifact | Frames / FPS | SHA-256 |
|---|---|---|
| `art-fidelity-tp_beach-71c58a99.mp4` | 72 frames, 24 fps, 1280x720 | `d850ad6f65582fcd01228b375a7d2240d51bc221bb79e4ce288d4b28dfc4fab6` |
| `art-fidelity-reference-compare.jpg` | still sheet | `87bd6060c55f2821b06ef4fa551d6d5bf200518e5390c51ef3ccd95d5eaad3e2` |

Motion check: 268,157 of 921,600 pixels (29%) differ by more than 8/255 between frame 0
and frame 71 (wind-driven grass, water ripples / foam, drifting clouds).

Assets: Poly Haven `coast_sand_01`, `sparse_grass`, `rocky_terrain_02` (CC0), with hashes in
`client-godot/assets/rebuild/PROVENANCE.md`. Shaders are original to this repo.

## Comparison with the owner reference (`713cd6e9…dfbcb05`)

Side by side in `art-fidelity-reference-compare.jpg` (reference frames at 1 s, 3.5 s, 6 s and 8.5 s).

**Verdict: FAIL against the cinematic floor.** This is the stylised real-time mobile look
(commercial blueprint V3), and it is clearly better than the pre-pass `final-*` shots: toon
water depth bands and foam, sky, fog, grade, tapered wind grass and PBR ground. It is still
visibly below the pre-rendered reference in:

- ship and harbour detail (no hero ship in the survival bay);
- water realism (no wake, no caustics);
- set-dressing density (no town or wildlife).

Not accepted as premium final graphics. Next targets: a hero ship in the bay, a richer
shoreline set, birds, and the Chapter 3 sea scene.
