"""Helpers for reading the project's autotile terrain table and encoding
TileMapLayer `tile_map_data` byte arrays.

Run from the project root. Used by `tools/build_levels.py`.
"""

from __future__ import annotations

import base64
import re
import struct

TILE_SIZE = 16

# Peering bit name -> neighbour offset (dx, dy), for terrain mode 0
# ("Match Corners and Sides").
PEERING_OFFSETS = {
    "right_side": (1, 0),
    "bottom_right_corner": (1, 1),
    "bottom_side": (0, 1),
    "bottom_left_corner": (-1, 1),
    "left_side": (-1, 0),
    "top_left_corner": (-1, -1),
    "top_side": (0, -1),
    "top_right_corner": (1, -1),
}


def load_autotile_table(tileset_scene: str) -> dict[frozenset[str], tuple[int, int]]:
    """Map a set of peering bits -> atlas coordinate in the autotile source."""
    text = open(tileset_scene).read()
    # Only the first atlas source ("autotile") carries terrain peering bits.
    start = text.index('[sub_resource type="TileSetAtlasSource"')
    end = text.index('[sub_resource type="TileSetAtlasSource"', start + 1)
    body = text[start:end]

    bits: dict[tuple[int, int], set[str]] = {}
    for match in re.finditer(r"^(\d+):(\d+)/0(?:/(\S+))?", body, re.M):
        coord = (int(match.group(1)), int(match.group(2)))
        prop = match.group(3)
        bits.setdefault(coord, set())
        if prop and prop.startswith("terrains_peering_bit/"):
            bits[coord].add(prop.split("/", 1)[1])

    return {frozenset(value): key for key, value in bits.items()}


def pick_tile(
    table: dict[frozenset[str], tuple[int, int]],
    solid: set[tuple[int, int]],
    cell: tuple[int, int],
) -> tuple[int, int]:
    """Choose the atlas tile whose peering bits best match `cell`'s neighbours."""
    x, y = cell

    def filled(dx: int, dy: int) -> bool:
        return (x + dx, y + dy) in solid

    wanted_bits = set()
    for name, (dx, dy) in PEERING_OFFSETS.items():
        if not filled(dx, dy):
            continue
        # A corner only counts when both of its adjacent sides are filled too;
        # otherwise the tileset has no variant for it and Godot ignores it.
        if name.endswith("_corner") and not (filled(dx, 0) and filled(0, dy)):
            continue
        wanted_bits.add(name)

    wanted = frozenset(wanted_bits)
    if wanted in table:
        return table[wanted]

    # No exact variant exists in the tileset; fall back to the closest one so
    # the level still renders sensibly instead of leaving a hole.
    return min(table.items(), key=lambda item: len(item[0] ^ wanted))[1]


def encode_tile_map_data(cells: dict[tuple[int, int], tuple[int, int, int, int]]) -> str:
    """Encode {(x, y): (source_id, atlas_x, atlas_y, alternative)} as base64."""
    out = bytearray(struct.pack("<H", 0))  # format version
    for (x, y), (source_id, atlas_x, atlas_y, alternative) in sorted(
        cells.items(), key=lambda item: (item[0][1], item[0][0])
    ):
        out += struct.pack("<hhHHHH", x, y, source_id, atlas_x, atlas_y, alternative)
    return base64.b64encode(bytes(out)).decode("ascii")
