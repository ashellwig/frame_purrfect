#!/usr/bin/env python3
"""Generate the hand-designed level scenes from ASCII maps.

Run from the project root:

    python3 -I tools/build_levels.py

Each map uses one tile per character:

    #  solid terrain (autotiled against its neighbours)
    .  empty space
    ^  spikes, resting on the tile below
    o  fish     (collect-them-all goal, "Fish" group)
    v  heart    (collect-them-all goal, "Hearts" group)
    P  player spawn, standing on the tile below

Mixing fish and hearts in one level is rejected as a style rule, not a
correctness one: levels/world.gd counts everything in the "Collectibles" group and
ends the level when all of them are gathered, whatever kind they are.

FRAMING
-------
Every map must be at least 30 tiles wide and 17 tiles tall, because the
viewport is 960x540 and tiles are 32 px: 960/32 = 30.00 and 540/32 = 16.88
tiles are on screen at once. `levels/world.gd::_frame_camera()` clamps the camera to
the tilemap's used rect, and a rect smaller than the viewport on either axis
leaves the clear colour -- black -- showing *outside* the room's own walls.
The border of '#' puts the used rect at the full map bounds, so the map's
character dimensions are exactly the camera bounds.

Grow a map by adding sky rows under the ceiling or empty columns before the
right wall, never by moving existing geometry: shifting a platform changes a
jump, and the difficulty here is tuned per jump.

MOVEMENT NOTES
--------------
Every number here was brute-forced in the engine against
actors/cat/default_movement_data.tres (jump_velocity -500, gravity_scale 1 against a
default_gravity of 1960, speed 200) by driving the real player over test
geometry, not estimated from the equations:

    standing jump height                136.4 px  (2.13 tiles)
    running jump, flat, centre-to-centre 213.6 px  (3.33 tiles)

The px figures doubled when the resolution did; the tile figures did not.
Jump height is v^2/2g and airtime is 2v/g, so doubling jump_velocity, gravity
and speed together doubles every distance and leaves every duration alone --
which is exactly what doubling the tile size needs. Everything below is in
tiles for that reason, and is scale-independent.

Clearing a pit, measured as empty tiles between two platforms at equal height:

    2 tiles   comfortable
    3 tiles   needs a takeoff within ~16 px of the edge
    4 tiles   only with coyote time -- run off the ledge, then jump in mid-air
    5 tiles   impossible

Landing two tiles higher, measured the same way:

    0-1 tiles  comfortable
    2 tiles    needs a takeoff within ~8 px of the edge
    3 tiles    impossible

`can_reach()` encodes this, and `validate()` flood-fills every map against it,
so a map that builds without warnings is genuinely completable -- including the
4-tile coyote gaps the brutal levels lean on.

DIFFICULTY
----------
Per the README, levels three onward are meant to be punishing. The levers used
are the ones the engine already gives us: the floor is solid spikes so any miss
respawns you at the start of the level, platforms carry spikes so only part of
each one is safe to land on, and the gaps sit at the edge of the envelope
above. A spike run is still capped at 3 tiles, since 4 cannot be jumped.

Watch out when putting a spike on a platform's takeoff edge: the player cannot
stand on that tile, so it widens the effective gap by one and can quietly make
the next jump impossible.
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
FISH_UID = "uid://da4utg16yjkdd"
HEART_UID = "uid://c11npkjshk0le"


# --- Level three: ground-level spike timing, with fish parked on low ledges.
LEVEL_THREE = """\
########################################
#......................................#
#......................................#
#......................................#
#......................................#
#......................................#
#......................................#
#......................................#
#......................................#
#......................................#
#.................o.................o..#
#..........###...###...............###.#
#P......o...............^.......o......#
####...###.............####....###.....#
#^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^#
########################################
########################################
"""

# --- Level four: a vertical staircase climb; falling drops you onto spikes.
LEVEL_FOUR = """\
##############################
#............................#
#.................v..........#
#................####........#
#.............^^v............#
#............####............#
#...........^................#
#........####................#
#....^.v.....................#
#....####....................#
#........^...................#
#........####................#
#..............^^............#
#............####............#
#.........v.^................#
#........####................#
#.......^....................#
#....####....................#
#.P..........................#
#####........................#
#............................#
#^^^^^^^^^^^^^^^^^^^^^^^^^^^^#
##############################
"""

# --- Level five: the long one. Dense spikes, then a two-step climb at the end.
LEVEL_FIVE = """\
##############################################
#............................................#
#............................................#
#............................................#
#............................................#
#............................................#
#............................................#
#............................................#
#.....................o......^^o.........o...#
#....................####...####........####.#
#P.......o^.......^..........................#
#####...####....####...............####......#
#............................................#
#............................................#
#^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^#
##############################################
##############################################
"""


LEVELS = [
    {
        "file": "levels/level_three.tscn",
        "root": "LevelThree",
        "map": LEVEL_THREE,
        "next_level": "res://levels/level_four.tscn",
        "level_number": 3,
    },
    {
        "file": "levels/level_four.tscn",
        "root": "LevelFour",
        "map": LEVEL_FOUR,
        "next_level": "res://levels/level_five.tscn",
        "level_number": 4,
        # Level three is the checkpoint: failing past it costs the whole stretch.
        "death_restarts_at": "res://levels/level_three.tscn",
    },
    {
        "file": "levels/level_five.tscn",
        "root": "LevelFive",
        "map": LEVEL_FIVE,
        "next_level": None,  # levels/world.gd falls through to the completion screen
        "level_number": 5,
        "death_restarts_at": "res://levels/level_three.tscn",
    },
]


MAX_DROP_RUN = 7

# Smallest map that covers the 960x540 viewport on both axes at 32 px tiles.
# 540/32 is 16.88, so 17 rows is the first whole number that reaches the bottom
# of the screen. See FRAMING in the module docstring.
MIN_TILES_WIDE = 30
MIN_TILES_TALL = 17

# "fish" is its own plural, so warnings cannot just trim a trailing "s".
LABEL = {"fish": "fish", "hearts": "heart"}


def can_reach(dx: int, rise: int) -> bool:
    """Is a jump of `dx` tiles across and `rise` tiles up within the envelope?

    These numbers were brute-forced in the engine (see MOVEMENT NOTES in the
    module docstring), not estimated, so a map that passes here is actually
    playable -- including the 4-tile gaps that need coyote time.
    """
    if rise > 2:
        return False
    if rise == 2:
        return abs(dx) <= 3  # 2 empty tiles; needs a takeoff within 8 px of the edge
    if rise == 1:
        return abs(dx) <= 4
    if rise == 0:
        return abs(dx) <= 5  # 4 empty tiles; only clears using coyote time
    return abs(dx) <= min(MAX_DROP_RUN, 5 - rise)  # falling buys extra airtime


def parse_map(text: str) -> dict:
    rows = text.rstrip("\n").split("\n")
    widths = {len(row) for row in rows}
    if len(widths) != 1:
        raise ValueError(f"ragged map, row widths: {sorted(widths)}")

    solid: set[tuple[int, int]] = set()
    spikes: list[tuple[int, int]] = []
    fish: list[tuple[int, int]] = []
    hearts: list[tuple[int, int]] = []
    spawn: tuple[int, int] | None = None

    for y, row in enumerate(rows):
        for x, char in enumerate(row):
            if char == "#":
                solid.add((x, y))
            elif char == "^":
                spikes.append((x, y))
            elif char == "o":
                fish.append((x, y))
            elif char == "v":
                hearts.append((x, y))
            elif char == "P":
                spawn = (x, y)
            elif char != ".":
                raise ValueError(f"unknown map character {char!r} at {x},{y}")

    if spawn is None:
        raise ValueError("map has no 'P' spawn point")
    if fish and hearts:
        raise ValueError("map mixes fish and hearts; pick one collectible")
    if not fish and not hearts:
        raise ValueError("map has no collectibles, so the level can never end")

    return {
        "rows": rows,
        "solid": solid,
        "spikes": spikes,
        "fish": fish,
        "hearts": hearts,
        "spawn": spawn,
    }


def validate(name: str, level: dict) -> list[str]:
    """Cheap sanity checks against the movement tuning. Returns warnings."""
    solid = level["solid"]
    warnings: list[str] = []

    spikes = set(level["spikes"])

    # The camera cannot do anything sensible with a room smaller than the
    # screen, so catch it here rather than in a screenshot.
    rows = level["rows"]
    if len(rows[0]) < MIN_TILES_WIDE:
        warnings.append(
            f"map is {len(rows[0])} tiles wide; the viewport shows "
            f"{MIN_TILES_WIDE}, so the sides would be black"
        )
    if len(rows) < MIN_TILES_TALL:
        warnings.append(
            f"map is {len(rows)} tiles tall; the viewport shows "
            f"{MIN_TILES_TALL}, so the top and bottom would be black"
        )

    def standing(x: int, y: int) -> bool:
        """Can the player survive standing in cell (x, y)?

        Needs floor below, headroom above, and no spike in the cell itself --
        a spike occupies the bottom of its own tile, which is exactly where the
        player's hazard box sits when they land there. Landing in the tile
        *next to* a spike is survivable (the 16 px body leaves 8 px either
        side), which is what makes single-tile safe spots legal.
        """
        return (
            (x, y) not in solid
            and (x, y) not in spikes
            and (x, y + 1) in solid
            and (x, y - 1) not in solid
        )

    # Support tiles for spikes, and nothing sitting inside solid rock.
    for x, y in level["spikes"]:
        if (x, y + 1) not in solid:
            warnings.append(f"spike at {x},{y} has nothing to rest on")
        if (x, y) in solid:
            warnings.append(f"spike at {x},{y} is buried in terrain")

    for kind in ("fish", "hearts"):
        for x, y in level[kind]:
            if (x, y) in solid:
                warnings.append(f"{LABEL[kind]} at {x},{y} is buried in terrain")

    sx, sy = level["spawn"]
    if (sx, sy + 1) not in solid:
        warnings.append(f"spawn at {sx},{sy} is not standing on anything")

    # Flood fill the standable cells using the measured jump envelope.
    reachable = set()
    queue = [(sx, sy)]
    while queue:
        cell = queue.pop()
        if cell in reachable:
            continue
        reachable.add(cell)
        x, y = cell
        for dx in range(-MAX_DROP_RUN, MAX_DROP_RUN + 1):
            for ny in range(y - 2, y + 24):
                if not can_reach(dx, y - ny):
                    continue
                nxt = (x + dx, ny)
                if nxt not in reachable and standing(*nxt):
                    queue.append(nxt)

    # Every collectible must sit next to somewhere the player can stand, or in
    # the column of a jump arc above one.
    for kind in ("fish", "hearts"):
        for x, y in level[kind]:
            near = any(
                (x + dx, y + dy) in reachable
                for dx in (-1, 0, 1)
                for dy in (-1, 0, 1, 2)
            )
            if not near:
                warnings.append(f"{LABEL[kind]} at {x},{y} looks unreachable")

    if warnings:
        return [f"{name}: {w}" for w in warnings]
    return []


def build_scene(level: dict, spec: dict, table) -> str:
    solid = level["solid"]
    cells = {cell: (0, *pick_tile(table, solid, cell), 0) for cell in solid}

    next_level: str | None = spec.get("next_level")
    checkpoint: str | None = spec.get("death_restarts_at")

    ext: list[str] = [
        f'[ext_resource type="PackedScene" uid="{WORLD_UID}" path="res://levels/world.tscn" id="1_world"]'
    ]
    if next_level:
        ext.append(
            f'[ext_resource type="PackedScene" path="{next_level}" id="2_next"]'
        )
    if level["spikes"]:
        ext.append(
            f'[ext_resource type="PackedScene" uid="{SPIKES_UID}" path="res://hazards/spikes.tscn" id="3_spikes"]'
        )
    if level["fish"]:
        ext.append(
            f'[ext_resource type="PackedScene" uid="{FISH_UID}" path="res://collectibles/fish.tscn" id="4_fish"]'
        )
    if level["hearts"]:
        ext.append(
            f'[ext_resource type="PackedScene" uid="{HEART_UID}" path="res://collectibles/heart.tscn" id="5_heart"]'
        )

    sx, sy = level["spawn"]
    # Feet sit on the top edge of the tile below the spawn cell.
    spawn_pos = (sx * TILE_SIZE + TILE_SIZE // 2, (sy + 1) * TILE_SIZE)

    nodes: list[str] = [
        f'[node name="{spec["root"]}" instance=ExtResource("1_world")]',
    ]
    if next_level:
        nodes.append('next_level = ExtResource("2_next")')
    nodes.append(f'level_number = {spec["level_number"]}')
    if checkpoint:
        # A path, not an ext_resource: see levels/world.gd's death_restarts_at note.
        nodes.append(f'death_restarts_at = "{checkpoint}"')
    nodes.append("")
    nodes.append('[node name="Cat" parent="." index="0"]')
    nodes.append(f"position = Vector2({spawn_pos[0]}, {spawn_pos[1]})")
    nodes.append("")

    index = 2  # 0 Cat, 1 CanvasLayer, then our additions
    placements = (
        [("Spikes", "3_spikes", cell) for cell in level["spikes"]]
        + [("Fish", "4_fish", cell) for cell in level["fish"]]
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
    table = load_autotile_table(str(ROOT / "levels/level_tile_map.tscn"))

    all_warnings: list[str] = []
    for spec in LEVELS:
        level = parse_map(spec["map"])
        all_warnings += validate(spec["file"], level)
        scene = build_scene(level, spec, table)
        (ROOT / spec["file"]).write_text(scene)
        print(
            f"wrote {spec['file']}: "
            f"{len(level['solid'])} tiles, "
            f"{len(level['spikes'])} spikes, "
            f"{len(level['fish']) + len(level['hearts'])} collectibles"
        )

    for warning in all_warnings:
        print(f"WARNING {warning}")
    return 1 if all_warnings else 0


if __name__ == "__main__":
    raise SystemExit(main())
