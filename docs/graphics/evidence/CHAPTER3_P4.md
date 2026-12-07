# Chapter 3 broadside: capture record (Phase 2 / P4)

- Code: `feat/chapter3-sailing` @ a336dfb5 (Godot 4.7.2, Mobile renderer, Vulkan via lavapipe under xvfb, 1280x720).
- Capture (engine frames, not a screen recording), from `client-godot/`:
  - `FIXED=24 SETTLE=2 SEQ=84:1 shoot.sh sail_broadside p4v` (84 frames)
  - `FIXED=24 SETTLE=2 SEQ=132:1 shoot.sh sail_sink p4vs` (132 frames)
  - `--fixed-fps 24` so each frame advances the simulation exactly 1/24 s (lavapipe is slower than real time).
- Encode: `ffmpeg -framerate 24 -i %04d.png -c:v libx264 -pix_fmt yuv420p -crf 20` -> 216 frames, 9.0 s.

| File | SHA-256 |
| --- | --- |
| `chapter3-broadside-p4.mp4` | `ec00008e71427e76bd70c401e9ea815214648f639ea5b761a05017c7c62d0601` |
| `chapter3-reference-compare.jpg` | `442bed5d066c25088bec191de54749543112f2f1081711e6f721057708ba2d37` |
| reference `graphics-references/cinematic-quality-floor-2026-10-17.mp4` | `713cd6e90c6f7d589a06eb3bd4b9b2d5ebeb9c0ff711b5de527a68460dfbcb05` |

Side-by-side: reference at 2.5 s / 6.5 s / 8.0 s (left) against our frames 10 / 24 / 104 (right).

## Verdict: FAIL against the cinematic floor

What works: both ships read clearly at gameplay distance, the sails are lit and double-sided, the
broadside smoke is shaded rather than flat white, the wake/spray FX follow the hull, the hull bars and
PORT/STARBOARD arc buttons are readable, and the privateer sinks once with one reward.

Why it is below the reference (visible in the sheet):
- The ships are low-poly CC0 kit models (Quaternius, one palette atlas); the reference galleon has
  planking, rigging, cannons and painted crosses at close range.
- No cannon close-up / camera cut, no muzzle fire light; our smoke is volume-less sprites.
- Water is our stylised shader in open sea; the reference has shoreline turquoise, foam and a coastline.

Closing that gap needs a detailed ship asset (artist-made or a licensed CC0 galleon), a cannon
close-up camera and fire-lit smoke. This record does not claim parity.
