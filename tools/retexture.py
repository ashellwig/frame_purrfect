#!/usr/bin/env python3
"""Rebuild the environment art at 32 px tiles, with colour and surface texture.

Run from the project root:

    python3 -I tools/retexture.py

The old art was two colours: black fill with a white outline, which at 16 px was
the right call -- there was no room for anything else, and a hard white edge is
what made the platforms readable. Doubling the tile size buys room for a surface,
so the fill becomes stone with grain and the top edge becomes a lit lip with moss
on it.

Source shapes are taken from the existing sheets rather than redrawn: the
autotiler in `tools/autotile.py` addresses tiles by atlas coordinate, and the
peering bits baked into `levels/level_tile_map.tscn` assume this exact arrangement. Any
hand-redraw would have to reproduce the grid cell for cell to keep every level
loading, so upscaling the proven layout and texturing it is both safer and
closer to what the shapes already are.

Noise is seeded, so re-running produces byte-identical output and the sheets do
not churn in git.
"""

from __future__ import annotations

import random
from pathlib import Path

from PIL import Image

ROOT = Path(__file__).resolve().parent.parent

BLACK = (0, 0, 0, 255)
WHITE = (255, 255, 255, 255)

# Cool stone, so the warm cat reads against it. The lip is noticeably lighter
# than the body: that contrast is what tells the player where they can stand.
STONE_DARK = (38, 40, 54, 255)
STONE = (52, 55, 72, 255)
STONE_LIGHT = (68, 72, 92, 255)
LIP = (120, 128, 150, 255)
LIP_HIGH = (158, 168, 190, 255)
MOSS = (74, 110, 78, 255)
MOSS_LIGHT = (98, 140, 96, 255)


def upscale(img: Image.Image, factor: int = 2) -> Image.Image:
    return img.resize((img.size[0] * factor, img.size[1] * factor), Image.NEAREST)


def texture_terrain(img: Image.Image, seed: int) -> Image.Image:
    """Recolour a black-fill / white-outline sheet into textured stone."""
    rng = random.Random(seed)
    out = upscale(img)
    px = out.load()
    w, h = out.size
    cell = 32  # tile size after upscaling

    for y in range(h):
        for x in range(w):
            r, g, b, a = px[x, y]
            if a == 0:
                continue
            if (r, g, b) == (255, 255, 255):
                # The white pixels are the lit lip that runs all the way round
                # a tile. Moss only grows on the upward-facing part, so work
                # out whether this pixel is near the top of ITS OWN tile cell.
                #
                # Checking "is the pixel above transparent" does not work here:
                # this is an atlas, so the rows above a tile's top edge belong
                # to the tile packed above it, not to open sky.
                in_cell_y = y % cell
                top_of_cell = in_cell_y < 4
                if top_of_cell and rng.random() < 0.5:
                    px[x, y] = MOSS_LIGHT if rng.random() < 0.4 else MOSS
                else:
                    px[x, y] = LIP_HIGH if rng.random() < 0.25 else LIP
            else:
                # Stone grain: three tones scattered so a large filled area
                # stops looking like a hole cut in the screen.
                roll = rng.random()
                if roll < 0.12:
                    px[x, y] = STONE_LIGHT
                elif roll < 0.42:
                    px[x, y] = STONE_DARK
                else:
                    px[x, y] = STONE
    return out


def recolour(img: Image.Image, fill: tuple, edge: tuple, seed: int,
             fill_alt: tuple | None = None) -> Image.Image:
    """Upscale a white-fill / black-outline sprite and give it colour."""
    rng = random.Random(seed)
    out = upscale(img)
    px = out.load()
    for y in range(out.size[1]):
        for x in range(out.size[0]):
            r, g, b, a = px[x, y]
            if a == 0:
                continue
            if (r, g, b) == (0, 0, 0):
                px[x, y] = edge
            else:
                px[x, y] = (
                    fill_alt if fill_alt and rng.random() < 0.3 else fill
                )
    return out


def main() -> int:
    jobs = [
        ("levels/tileset.png", lambda im: texture_terrain(im, 1)),
        ("levels/slopes.png", lambda im: texture_terrain(im, 2)),
        ("levels/slopes_flipped.png", lambda im: texture_terrain(im, 3)),
        # Spikes are a hazard, so they stay cold and metallic rather than
        # joining the stone -- the player has to read them as "not terrain" in
        # a glance.
        (
            "hazards/spikes.png",
            lambda im: recolour(im, (176, 182, 198, 255), (30, 32, 44, 255), 4,
                                (214, 220, 232, 255)),
        ),
        # Collectibles keep a dark outline so they stay legible against both
        # the stone and the black sky.
        (
            "collectibles/fish.png",
            lambda im: recolour(im, (130, 190, 214, 255), (26, 38, 52, 255), 5,
                                (176, 220, 236, 255)),
        ),
        (
            "collectibles/heart.png",
            lambda im: recolour(im, (214, 72, 88, 255), (48, 18, 26, 255), 6,
                                (238, 110, 120, 255)),
        ),
    ]

    # The 16 px originals are the only copy of these shapes, and this script
    # overwrites in place -- so keep them, and always generate FROM them. That
    # makes a second run produce the same bytes instead of upscaling twice.
    source_dir = ROOT / "art" / "source"
    source_dir.mkdir(parents=True, exist_ok=True)

    for name, fn in jobs:
        path = ROOT / name
        # art/source/ keeps flat copies; only the destination is in a feature folder.
        source = source_dir / Path(name).name
        if not source.exists():
            Image.open(path).convert("RGBA").save(source)
            print(f"  (kept original {name} in art/source/)")
        before = Image.open(source).convert("RGBA")
        after = fn(before)
        after.save(path)
        print(f"  {name}: {before.size[0]}x{before.size[1]} -> "
              f"{after.size[0]}x{after.size[1]}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
