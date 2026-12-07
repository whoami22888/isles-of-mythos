#!/usr/bin/env python3
"""Bake the UTC Company palette of the CC0 Quaternius Pirate Kit atlas.

Free pirates keep Atlas_Pirate's reds and browns; UTC privateers wear navy,
slate and brass. Baking it offline keeps a 1M-pixel recolour off the phone.
Keep SWAP in step with IslesPirateCast (client-godot/gameplay/survival/pirate_cast.gd).

Usage: scripts/make_utc_pirate_atlas.py <Atlas_Pirate.png> <out.png>
"""
import sys

from PIL import Image

SWAP = {
    (0x8B, 0x1E, 0x1F): (0x1D, 0x2C, 0x55),  # red coat / bandana -> navy
    (0x5A, 0x3F, 0x28): (0x24, 0x32, 0x4F),  # brown cloth -> slate
    (0x88, 0x5E, 0x38): (0x2E, 0x3A, 0x57),
    (0x57, 0x41, 0x2C): (0x2A, 0x33, 0x48),
    (0x41, 0x32, 0x27): (0x20, 0x28, 0x3A),
    (0xA7, 0x4D, 0x29): (0xBD, 0xB6, 0xAA),  # officer's red beard -> grey
    (0xD6, 0xA7, 0x4E): (0xE0, 0xB8, 0x4A),  # gold -> brass
}
TOLERANCE = 5  # per channel, 0..255


def _close(pixel, colour) -> bool:
    """True when an RGB pixel is within TOLERANCE of a palette colour."""
    return all(abs(channel - want) <= TOLERANCE for channel, want in zip(pixel, colour))


def recolour(image: Image.Image) -> Image.Image:
    """Returns an RGBA copy with each SWAP source colour replaced."""
    out = image.convert("RGBA")
    pixels = out.load()
    for row in range(out.height):
        for col in range(out.width):
            red, green, blue, alpha = pixels[col, row]
            for src, dst in SWAP.items():
                if _close((red, green, blue), src):
                    pixels[col, row] = (*dst, alpha)
                    break
    return out


if __name__ == "__main__":
    if len(sys.argv) != 3:
        sys.exit(__doc__)
    recolour(Image.open(sys.argv[1])).save(sys.argv[2], optimize=True)
