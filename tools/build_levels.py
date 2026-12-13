#!/usr/bin/env python3
"""Generate the hand-designed level scenes from ASCII maps.

Run from the project root:

    python3 -I tools/build_levels.py

Each map uses one tile per character:

    #  solid terrain (autotiled against its neighbours)
    .  empty space
    ^  spikes, resting on the tile below
    o  bone     (collect-them-all goal, "Bones" group)
    v  heart    (collect-them-all goal, "Hearts" group)
    P  player + shiba spawn, standing on the tile below

A level must use only one collectible type: both bone.gd and heart.gd end the
level when the last member of *their own* group is picked up, so mixing the two
would let a level finish early.

Tuning notes used while laying these out. Measured in-engine against
default_movement_data.tres (jump_velocity -250, gravity_scale 1, speed 100):

    standing jump height   34.1 px  (2.13 tiles)
    running jump distance  53.4 px  (3.33 tiles)

So the rules the maps below stick to are:

  * a climb is at most 2 tiles (34.1 px leaves ~2 px of margin over 32 px);
  * a 2-tile climb never also asks for more than 1 tile of horizontal gap,
    since only ~26 px of travel happens before the jump reaches its apex;
  * a spike run is at most 3 tiles wide.
"""

from __future__ import annotations

import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))

from autotile import (  # noqa: E402
    TILE_SIZE,
    encode_tile_map_data,
    load_autotile_table,
    pick_tile,
)

ROOT = Path(__file__).resolve().parent.parent

WORLD_UID = "uid://b0r4rsjac7a2f"
SPIKES_UID = "uid://ntc43s3ehaxb"
BONE_UID = "uid://da4utg16yjkdd"
HEART_UID = "uid://c11npkjshk0le"


# --- Level three: ground-level spike timing, with bones parked on low ledges.
LEVEL_THREE = """\
####################################
#..................................#
#..................................#
#..................................#
#..................................#
#....o.........o...........o.......#
#...####......####........####.....#
#P......^^........^^^.........^^...#
####################################
####################################
####################################
"""

# --- Level four: a vertical staircase climb; falling drops you onto spikes.
LEVEL_FOUR = """\
#########################
#.......................#
#.......................#
#...............v.......#
#..............####.....#
#...........v...........#
#..........####.........#
#.......v...............#
#......####.............#
#...v...................#
#..####.................#
#P.....^^.....^^^.......#
#########################
#########################
"""

# --- Level five: the long one. Dense spikes, then a two-step climb at the end.
LEVEL_FIVE = """\
########################################
#......................................#
#......................................#
#..........................o...........#
#.........................####.........#
#....o.........o.......o...............#
#...####......####....####.............#
#P.....^^.......^^^......^^......^^^...#
########################################
########################################
########################################
"""


LEVELS = [
    {
        "file": "level_three.tscn",
        "root": "LevelThree",
        "map": LEVEL_THREE,
        "next_level": "res://level_four.tscn",
    },
    {
        "file": "level_four.tscn",
        "root": "LevelFour",
        "map": LEVEL_FOUR,
        "next_level": "res://level_five.tscn",
    },
    {
        "file": "level_five.tscn",
        "root": "LevelFive",
        "map": LEVEL_FIVE,
        "next_level": None,  # world.gd falls through to the completion screen
    },
]


def parse_map(text: str) -> dict:
    rows = text.rstrip("\n").split("\n")
    widths = {len(row) for row in rows}
    if len(widths) != 1:
        raise ValueError(f"ragged map, row widths: {sorted(widths)}")

    solid: set[tuple[int, int]] = set()
    spikes: list[tuple[int, int]] = []
    bones: list[tuple[int, int]] = []
    hearts: list[tuple[int, int]] = []
    spawn: tuple[int, int] | None = None

    for y, row in enumerate(rows):
        for x, char in enumerate(row):
            if char == "#":
                solid.add((x, y))
            elif char == "^":
                spikes.append((x, y))
            elif char == "o":
                bones.append((x, y))
            elif char == "v":
                hearts.append((x, y))
            elif char == "P":
                spawn = (x, y)
            elif char != ".":
                raise ValueError(f"unknown map character {char!r} at {x},{y}")

    if spawn is None:
        raise ValueError("map has no 'P' spawn point")
    if bones and hearts:
        raise ValueError("map mixes bones and hearts; pick one collectible")
    if not bones and not hearts:
        raise ValueError("map has no collectibles, so the level can never end")

    return {
        "rows": rows,
        "solid": solid,
        "spikes": spikes,
        "bones": bones,
        "hearts": hearts,
        "spawn": spawn,
    }


def validate(name: str, level: dict) -> list[str]:
    """Cheap sanity checks against the movement tuning. Returns warnings."""
    solid = level["solid"]
    warnings: list[str] = []

    def standing(x: int, y: int) -> bool:
        """Can the player stand in cell (x, y)? Needs floor below and headroom."""
        return (x, y) not in solid and (x, y + 1) in solid and (x, y - 1) not in solid

    # Support tiles for spikes, and nothing sitting inside solid rock.
    for x, y in level["spikes"]:
        if (x, y + 1) not in solid:
            warnings.append(f"spike at {x},{y} has nothing to rest on")
        if (x, y) in solid:
            warnings.append(f"spike at {x},{y} is buried in terrain")

    for kind in ("bones", "hearts"):
        for x, y in level[kind]:
            if (x, y) in solid:
                warnings.append(f"{kind[:-1]} at {x},{y} is buried in terrain")

    sx, sy = level["spawn"]
    if (sx, sy + 1) not in solid:
        warnings.append(f"spawn at {sx},{sy} is not standing on anything")

    # Flood fill the standable cells, allowing: walking, dropping any distance,
    # and jumping up to 2 tiles while crossing at most (3 - rise) tiles.
    reachable = set()
    queue = [(sx, sy)]
    while queue:
        cell = queue.pop()
        if cell in reachable:
            continue
        reachable.add(cell)
        x, y = cell
        for dx in range(-3, 4):
            for ny in range(y - 2, y + 24):
                rise = y - ny
                if rise > 0 and abs(dx) + rise > 3:
                    continue
                nxt = (x + dx, ny)
                if nxt not in reachable and standing(*nxt):
                    queue.append(nxt)

    # Every collectible must sit next to somewhere the player can stand, or in
    # the column of a jump arc above one.
    for kind in ("bones", "hearts"):
        for x, y in level[kind]:
            near = any(
                (x + dx, y + dy) in reachable
                for dx in (-1, 0, 1)
                for dy in (-1, 0, 1, 2)
            )
            if not near:
                warnings.append(f"{kind[:-1]} at {x},{y} looks unreachable")

    if warnings:
        return [f"{name}: {w}" for w in warnings]
    return []


def build_scene(level: dict, root_name: str, next_level: str | None, table) -> str:
    solid = level["solid"]
    cells = {cell: (0, *pick_tile(table, solid, cell), 0) for cell in solid}

    ext: list[str] = [
        f'[ext_resource type="PackedScene" uid="{WORLD_UID}" path="res://world.tscn" id="1_world"]'
    ]
    if next_level:
        ext.append(
            f'[ext_resource type="PackedScene" path="{next_level}" id="2_next"]'
        )
    if level["spikes"]:
        ext.append(
            f'[ext_resource type="PackedScene" uid="{SPIKES_UID}" path="res://spikes.tscn" id="3_spikes"]'
        )
    if level["bones"]:
        ext.append(
            f'[ext_resource type="PackedScene" uid="{BONE_UID}" path="res://bone.tscn" id="4_bone"]'
        )
    if level["hearts"]:
        ext.append(
            f'[ext_resource type="PackedScene" uid="{HEART_UID}" path="res://heart.tscn" id="5_heart"]'
        )

    sx, sy = level["spawn"]
    # Feet sit on the top edge of the tile below the spawn cell.
    spawn_pos = (sx * TILE_SIZE + TILE_SIZE // 2, (sy + 1) * TILE_SIZE)

    nodes: list[str] = [
        f'[node name="{root_name}" instance=ExtResource("1_world")]',
    ]
    if next_level:
        nodes.append('next_level = ExtResource("2_next")')
    nodes.append("")
    nodes.append('[node name="shiba" parent="." index="0"]')
    nodes.append(f"position = Vector2({spawn_pos[0]}, {spawn_pos[1]})")
    nodes.append("")
    nodes.append('[node name="Player" parent="." index="1"]')
    nodes.append(f"position = Vector2({spawn_pos[0]}, {spawn_pos[1]})")
    nodes.append("")

    index = 3  # 0 shiba, 1 Player, 2 CanvasLayer, then our additions
    placements = (
        [("Spikes", "3_spikes", cell) for cell in level["spikes"]]
        + [("Bone", "4_bone", cell) for cell in level["bones"]]
        + [("Heart", "5_heart", cell) for cell in level["hearts"]]
    )
    counters: dict[str, int] = {}
    for base_name, res_id, (x, y) in placements:
        counters[base_name] = counters.get(base_name, 0) + 1
        suffix = "" if counters[base_name] == 1 else str(counters[base_name])
        pos_x = x * TILE_SIZE + TILE_SIZE // 2
        pos_y = y * TILE_SIZE + TILE_SIZE // 2
        nodes.append(
            f'[node name="{base_name}{suffix}" parent="." index="{index}" '
            f'instance=ExtResource("{res_id}")]'
        )
        nodes.append(f"position = Vector2({pos_x}, {pos_y})")
        nodes.append("")
        index += 1

    nodes.append(f'[node name="LevelTileMap" parent="." index="{index}"]')
    nodes.append(f'tile_map_data = PackedByteArray("{encode_tile_map_data(cells)}")')

    header = "[gd_scene load_steps=%d format=4]" % (len(ext) + 1)
    return "\n".join([header, "", *ext, "", *nodes]) + "\n"


def main() -> int:
    table = load_autotile_table(str(ROOT / "level_tile_map.tscn"))

    all_warnings: list[str] = []
    for spec in LEVELS:
        level = parse_map(spec["map"])
        all_warnings += validate(spec["file"], level)
        scene = build_scene(level, spec["root"], spec["next_level"], table)
        (ROOT / spec["file"]).write_text(scene)
        print(
            f"wrote {spec['file']}: "
            f"{len(level['solid'])} tiles, "
            f"{len(level['spikes'])} spikes, "
            f"{len(level['bones']) + len(level['hearts'])} collectibles"
        )

    for warning in all_warnings:
        print(f"WARNING {warning}")
    return 1 if all_warnings else 0


if __name__ == "__main__":
    raise SystemExit(main())
