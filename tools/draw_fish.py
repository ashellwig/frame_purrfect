#!/usr/bin/env python3
"""Draw the fish collectible at the game's native resolution.

Run from the project root:

    python3 -I tools/draw_fish.py

Writes `collectibles/fish.png` (16x16, what `collectibles/fish.tscn` shows) and a blown-up preview to
`art/fish_preview.png`.

16x16 with a white fill and a black outline matches the heart and the bone it
replaces, so the collectibles still read as a set. The shape is described by
scanlines rather than an ASCII block because the forked tail needs the body
junction to stay exactly two pixels tall -- flare it any earlier and the tail
merges into the body into one anonymous blob.
"""

from __future__ import annotations

import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))

from pixelart import blank, fill_ranges, inspect, outline, put, to_image  # noqa: E402

ROOT = Path(__file__).resolve().parent.parent

SIZE = 16

# Head on the left, forked tail on the right. Rows 4-11, leaving a 1 px margin
# all round for the outline to occupy.
BODY = {
    4: [(5, 6), (13, 14)],      # dorsal fin; upper tail tip
    5: [(4, 8), (12, 14)],      # back; tail fan
    6: [(2, 9), (12, 14)],      # body; fan -- the x10-11 gap here is the notch
    7: [(1, 9), (10, 14)],      # snout, peduncle and fan all join on this row
    8: [(1, 9), (10, 14)],
    9: [(2, 9), (12, 14)],      # belly; fan -- notch again
    10: [(4, 8), (12, 14)],     # ventral fin; fan
    11: [(13, 14)],             # lower tail tip
}

EYE = (3, 7)


def build() -> list[list[str]]:
    cells = blank(SIZE, SIZE)
    fill_ranges(cells, BODY)
    outline(cells)
    put(cells, *EYE, "#")
    return cells


def main() -> int:
    img = to_image(build())
    img.save(ROOT / "collectibles/fish.png")
    art = ROOT / "art"
    art.mkdir(exist_ok=True)
    inspect(img).convert("RGB").save(art / "fish_preview.png")
    print(f"wrote collectibles/fish.png ({img.size[0]}x{img.size[1]})")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
