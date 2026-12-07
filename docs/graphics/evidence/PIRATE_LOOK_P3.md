# Pirate look (PR #366): motion evidence

Real Godot 4.7.2 engine frames (Vulkan mobile renderer, 1280x720, `--fixed-fps 24`),
captured with `IOM_CAST_SEQ=36:1 IOM_CAST_CLIP=<clip> tests/render_cast.gd`:
the six-actor lineup (free crew: bosun, gunner, Silas; UTC: officer, marine, gunner)
plays Idle, Sword_Slash, Wave and Walk (36 frames each, 6.0 s total).

| File | SHA-256 |
|---|---|
| pirate-cast-motion.mp4 (engine frames, 144 @ 24 fps, crf 26) | 90f9f407b7147448d911c311ad23ce5785de81d84cd7b3823c196c6e6cd6c57b |
| pirate-cast-vs-reference.mp4 (left: build, right: reference) | f11d7d82f38bcbecc36668de9cb2bfa5fc49c76f7b685b8ed8edf332ae61869d |
| reference: graphics-references/cinematic-quality-floor-2026-10-17.mp4 | 713cd6e90c6f7d589a06eb3bd4b9b2d5ebeb9c0ff711b5de527a68460dfbcb05 |
| pirate-cast-slash-frames.jpg (Sword_Slash frames 0/9/18/27) | see git |

## What the motion shows

- Every actor animates; no T-pose, no frozen rig, no foot sliding in Idle.
- Sword_Slash now plays once and settles (frame 27 is back at rest). Before the
  fix the alias copied a looping clip, so boarders slashed forever.
- The lute prop stays hidden through every clip.
- Free crew (red/tan) and UTC (navy/white) palettes read apart in motion.

## Verdict: FAIL against the cinematic floor (not admitted as premium final art)

Same standing as `CHAPTER3_P4.md`: this is WIP rebuild content, not a claim of parity.
It replaces the previous live stand-ins (UMC `Farmer.glb` for Silas and the crew),
which were the same low-poly CC0 tier, so no scene drops below what was already live.

What improved: coats, tricorns/bandanas, sashes, boots and cutlasses/pistols read as
pirates and privateers in motion; attacks finish; free crew and UTC read apart.

Why it is below the reference: stylised low-poly kit characters with one palette
atlas; no PBR detail, no close-up grooming; daylight beach lighting without the
reference's depth. Closing the gap needs artist-made or licensed detailed
characters; until then this cast stays WIP.
