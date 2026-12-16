#!/usr/bin/env python3
"""Grow the hand-drawn levels' rooms until they cover the viewport.

Run from the project root:

    python3 -I tools/frame_hand_levels.py

Levels three to five come from the ASCII maps in `tools/build_levels.py`, so
resizing them is a text edit. Levels one and two were drawn in the Godot editor
and only exist as a `tile_map_data` byte array, which is why they need this.

WHY
---
`levels/world.gd::_frame_camera()` clamps the camera to the tilemap's used rect. The
viewport is 960x540 with 32 px tiles, so 30.00 x 16.88 tiles are on screen; a
used rect smaller than that on either axis cannot fill the frame and the clear
colour -- black -- shows outside the room's own walls. Level one was 28x12 and
level two 24x10, both drawn for the old 384x216 viewport (24 x 13.5 tiles).

WHAT IT DOES NOT DO
-------------------
It never moves an existing cell. The room only grows up and to the right, so
every tile keeps the coordinate it was drawn at and no jump changes length.
What gets added is a ceiling, a right wall, the left wall's extension up to the
new ceiling, and the bottom row carried across to the new right wall.

Existing tiles are kept byte for byte, including level one's slope at (6, 5),
which comes from the second atlas source and has a triangular collision polygon
that nothing in the ASCII pipeline can express. Only cells whose neighbourhood
actually gained a tile are re-autotiled, so the old edge pieces stop looking
like edges where new rock now sits against them.

Running it twice is a no-op: a room already at or over the target is left
alone.
"""

from __future__ import annotations

import base64
import re
import struct
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))

from autotile import load_autotile_table, pick_tile  # noqa: E402

ROOT = Path(__file__).resolve().parent.parent

# Must match MIN_TILES_WIDE / MIN_TILES_TALL in build_levels.py.
MIN_TILES_WIDE = 30
MIN_TILES_TALL = 17

LEVELS = ["levels/level_one.tscn", "levels/level_two.tscn"]

DATA_RE = re.compile(r'tile_map_data = PackedByteArray\("([^"]*)"\)')


def decode(blob: str) -> dict[tuple[int, int], tuple[int, int, int, int]]:
    """Decode a `tile_map_data` blob to {(x, y): (source, ax, ay, alt)}."""
    raw = base64.b64decode(blob)
    version = struct.unpack_from("<H", raw, 0)[0]
    if version != 0:
        raise ValueError(f"unexpected tile_map_data format version {version}")
    cells = {}
    for off in range(2, len(raw), 12):
        x, y, source, ax, ay, alt = struct.unpack_from("<hhHHHH", raw, off)
        cells[(x, y)] = (source, ax, ay, alt)
    return cells


def encode(cells: dict[tuple[int, int], tuple[int, int, int, int]]) -> str:
    out = bytearray(struct.pack("<H", 0))
    for (x, y), value in sorted(cells.items(), key=lambda item: item[0][::-1]):
        out += struct.pack("<hhHHHH", x, y, *value)
    return base64.b64encode(bytes(out)).decode("ascii")


def frame_cells(
    cells: dict[tuple[int, int], tuple[int, int, int, int]],
) -> set[tuple[int, int]]:
    """Which cells to add so the room covers the viewport.

    Grows upward and rightward only, so existing coordinates never move.
    """
    xs = [x for x, _ in cells]
    ys = [y for _, y in cells]
    left, right = min(xs), max(xs)
    top, bottom = min(ys), max(ys)

    new_right = max(right, left + MIN_TILES_WIDE - 1)
    new_top = min(top, bottom - MIN_TILES_TALL + 1)

    added: set[tuple[int, int]] = set()
    # Ceiling across the top of the new room.
    for x in range(left, new_right + 1):
        added.add((x, new_top))
    # Left wall up to it, and a right wall down the whole height.
    for y in range(new_top, bottom + 1):
        added.add((left, y))
        added.add((new_right, y))
    # Carry the bottom row across to the new right wall, so the floor the
    # player is standing on does not just stop in mid-air.
    for x in range(right, new_right + 1):
        added.add((x, bottom))

    return {cell for cell in added if cell not in cells}


def main() -> int:
    table = load_autotile_table(str(ROOT / "levels/level_tile_map.tscn"))
    changed = 0

    for name in LEVELS:
        path = ROOT / name
        text = path.read_text()
        matches = [m for m in DATA_RE.finditer(text) if m.group(1)]
        if len(matches) != 1:
            print(f"ERROR {name}: expected one non-empty tile_map_data, "
                  f"found {len(matches)}")
            return 1

        match = matches[0]
        cells = decode(match.group(1))
        added = frame_cells(cells)

        xs = [x for x, _ in cells]
        ys = [y for _, y in cells]
        before = (max(xs) - min(xs) + 1, max(ys) - min(ys) + 1)

        if not added:
            print(f"{name}: already {before[0]}x{before[1]} tiles, nothing to do")
            continue

        merged = dict(cells)
        for cell in added:
            merged[cell] = (0, 0, 0, 0)  # placeholder; autotiled below
        solid = set(merged)

        # Re-autotile the new cells, plus any source-0 cell that now has a
        # neighbour it did not have before. Everything else is left byte for
        # byte, which is what preserves the hand-drawn interior.
        touched = set(added)
        for cell in cells:
            if merged[cell][0] != 0:
                continue  # a second-source tile (the slope); never regenerate
            x, y = cell
            box = {
                (x + dx, y + dy)
                for dx in (-1, 0, 1)
                for dy in (-1, 0, 1)
            }
            if box & added:
                touched.add(cell)

        retiled = 0
        for cell in sorted(touched):
            atlas = pick_tile(table, solid, cell)
            value = (0, atlas[0], atlas[1], 0)
            if cell in cells and cells[cell] != value:
                retiled += 1
            merged[cell] = value

        xs = [x for x, _ in merged]
        ys = [y for _, y in merged]
        after = (max(xs) - min(xs) + 1, max(ys) - min(ys) + 1)

        path.write_text(
            text[: match.start(1)] + encode(merged) + text[match.end(1):]
        )
        print(
            f"{name}: {before[0]}x{before[1]} -> {after[0]}x{after[1]} tiles, "
            f"{len(cells)} -> {len(merged)} cells "
            f"({len(added)} added, {retiled} existing re-autotiled)"
        )
        changed += 1

    if changed:
        print("re-import with: Godot --headless --import")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
