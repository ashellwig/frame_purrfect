#!/usr/bin/env python3
"""Draw the cat sprite sheets at the game's native resolution.

Run from the project root:

    python3 -I tools/draw_cat.py

Writes one sheet per coat:

  * `actors/cat/cat_sprite_orange_tabby.png`
  * `actors/cat/cat_sprite_tortoiseshell.png`
  * `art/cat_frames/<coat>/<name>.png`  -- one file per frame, for Pixelorama
  * `art/cat_frames/<coat>/preview_*`   -- blown-up previews for eyeballing

Frames are 24x20 with the paws on the bottom row, so `actors/cat/cat.tscn` shows them at
scale 1.0 with the sprite offset 10 px above the body origin.

Characters in the grids name a *role*, not a colour -- see `tools/coats.py`.
Both coats share one silhouette, so an anatomy fix lands on both; what differs
is the palette and the marking map, because a tortoiseshell is not a recoloured
tabby. Tabbies get stripes that follow the body; torties get irregular patches
that ignore it.

The torso is hand-placed because a 20 px animal lives or dies by its
silhouette. At this size what makes it read as a cat rather than a dog is the
tail: upright with a forward hook at the tip, instead of curled over the back.
The ears are tall triangles and the face is flat -- no protruding muzzle, which
is the other thing that would push it towards a dog.

The legs are generated per frame from a walk-cycle phase, which is what makes
the run read as motion rather than as four static posts.
"""

from __future__ import annotations

import math
import sys
from pathlib import Path

from PIL import Image, ImageDraw

sys.path.insert(0, str(Path(__file__).resolve().parent))
from coats import COATS  # noqa: E402

ROOT = Path(__file__).resolve().parent.parent

# The shape grids below are authored at the original 24x20 and doubled, then
# detail is added on top at the full size. Re-authoring 40 rows by hand would
# have thrown away a silhouette that already reads as a cat; this keeps it and
# spends the new pixels on the things that were impossible before -- an eye with
# a highlight, separated toes, ear tufts and finer stripes.
SHAPE_W = 24
SHAPE_H = 15
FRAME_W = 48
FRAME_H = 40
LEG_TOP = 30  # first row the legs occupy, at full size

# Rows 0-14: ears, head, upright hooked tail and torso, facing right.
#
# Over the flat white original this adds a chest and muzzle in the light tone
# (`L`), a shadow along the underside (`D`), and an actual eye -- iris plus
# pupil rather than a single black dot. The jaw and nose carry an outline pixel
# so the face still reads once the terrain behind it has texture.
TORSO = """\
...BBB..........B...B...
..BBB..........BBB.BBB..
..BB...........BBBBBBBB.
..BB...........BBBBBBBB.
..BB...........BBBEoBBB.
..BBB.........BBBBBBBpo.
..BBB.........LBBBBBBo..
...BBB........LLBBBBB...
..BBBBBBBBBBBBLLBBBB....
...BBBBBBBBBBBBLLBBB....
...BBBBBBBBBBBBBLBBB....
....BBBBBBBBBBBBBBB.....
....DBBBBBBBBBBBBB......
....DDBBBBBBBBBBB.......
.....DDDDDDDDDDDD.......\
"""

# Tabby: a forehead mark, ringed tail, and vertical body stripes. Stripes run
# across the spine, so they sit on rows 8-11 and stop short of the belly.
MARKINGS = {
    "orange_tabby": """\
........................
........................
..M............MM.MM....
...............M.M.M....
..M.....................
..M.....................
........................
........................
.......M..M..M..........
.......M..M..M..........
.......M..M..M..........
.......M..M..M..........
........................
........................
........................\
""",
    # Tortie: asymmetric blotches that deliberately cut across the anatomy --
    # a brow patch kept clear of the eye, one over the ribs, one on the rump.
    # Keeping it off the eye matters: a patch there reads as a mask, and a
    # patch spanning the whole forehead reads as a hat.
    "tortoiseshell": """\
........................
........................
..M............MMM......
..M............MM.......
........................
........................
........................
........................
......MMMM..............
.....MMMMMM.............
.....MMMMM..............
......MMM...............
..........MMMM..........
..........MMMMM.........
...........MMMM.........\
""",
}

# The airborne poses are whole hand-drawn frames rather than the standing torso
# with shorter legs. Reusing the torso is what made the cat look like it was
# levitating: the silhouette never changed, so only the legs moved.
#
# What sells a leap is the body axis tilting off horizontal. Stretching it and
# splaying the limbs was not enough on its own -- the pose still read as a
# static jump. Here the spine climbs from the rump at the lower left to the
# chest at the upper right, the limbs are thrown fore and aft along that axis,
# and the tail whips out behind.
RISE = """\
........................
..................B..B..
.................BB.BB..
.................BBBBB..
...BB...........BBBBBBB.
.BBB............BBBBEoBB
.BB.............BBBBBBpo
..BB...........LLBBBBBB.
...BB.......BBBLLBB.....
....BB...BBBBBBBBBB.....
......BBBBBBBBBBBBB.....
....BBBBBBBBBBBBBDD.....
....BBBBBBBBBBB...DBB...
....DBBBBBBB.......DBB..
....DDDBB............BB.
...DDB..................
..BBD...................
.BB.....................
........................
........................\
"""

# Braced to land: body level, all four legs reaching down, tail up.
FALL = """\
........................
........................
...BB...................
..BBB.............B..B..
..BB.............BB.BB..
..BB.............BBBBB..
...BB...........BBBBEoBB
....BBB.........BBBBBBpo
....BBBBBBB.....LLBBBBB.
....BBBBBBBBBBB..LBBBB..
....BBBBBBBBBBBBBBBBB...
....DBBBBBBBBBBBBB......
......DDBBBBBBBBBB......
....DDD....BBBBBDD......
...DDB.........BBDBB....
..................DBB...
...................BB...
........................
........................
........................\
"""

# Each leg is (hip_x, phase_offset). Hind pair on the left, front pair on the
# right; a trot moves the near front leg with the far hind leg, so those share
# a phase.
LEGS = [
    {"hip": 18, "far": True, "phase": 0.0},  # hind, far side
    {"hip": 10, "far": False, "phase": math.pi},  # hind, near side
    {"hip": 28, "far": True, "phase": math.pi},  # front, far side
    {"hip": 34, "far": False, "phase": 0.0},  # front, near side
]

# Markings go on the coat, not on the face or the chest fur, so they only
# replace these.
MARKABLE = {"B", "D"}


def parse(grid: str, width: int = SHAPE_W) -> list[list[str]]:
    rows = grid.split("\n")
    for y, row in enumerate(rows):
        if len(row) != width:
            raise ValueError(f"row {y} is {len(row)} wide, expected {width}: {row!r}")
    return [list(row) for row in rows]


def upscale2x(cells: list[list[str]]) -> list[list[str]]:
    """Double a shape grid into the full frame, anchored at the top left."""
    out = blank()
    for y, row in enumerate(cells):
        for x, char in enumerate(row):
            if char == ".":
                continue
            for dy in range(2):
                for dx in range(2):
                    put(out, x * 2 + dx, y * 2 + dy, char)
    return out


def blank() -> list[list[str]]:
    return [["." for _ in range(FRAME_W)] for _ in range(FRAME_H)]


def put(cells: list[list[str]], x: int, y: int, char: str) -> None:
    if 0 <= x < FRAME_W and 0 <= y < FRAME_H:
        cells[y][x] = char


def draw_leg(
    cells: list[list[str]], hip_x: int, swing: int, lift: int, far: bool, top: int
) -> None:
    """Draw one 4 px limb from the hip down to a 6 px paw.

    `swing` shifts the paw forward (+) or back (-); `lift` raises it off the
    ground so a leg mid-stride does not look planted. The far pair uses the
    shadow tone, which is what separates the two sides of the animal.
    """
    char = "D" if far else "B"
    paw_y = FRAME_H - 1 - lift
    span = paw_y - top
    # Never let a limb slope past 1:1 -- a lifted leg has little height left to
    # travel in, and an unclamped swing turns it into a horizontal bar.
    swing = max(-span, min(span, swing))
    for step in range(span + 1):
        t = step / span if span else 0.0
        x = hip_x + round(swing * t)
        for dx in range(4):
            put(cells, x + dx, top + step, char)
    paw_x = hip_x + swing
    # Pale toes with dark splits. Six pixels of paw is the clearest thing the
    # extra resolution buys -- at 3 px a paw could only be a blunt stub.
    tone = "L" if not far else "D"
    for dx in range(6):
        put(cells, paw_x + dx, paw_y - 1, tone)
        put(cells, paw_x + dx, paw_y, tone)
    if not far:
        put(cells, paw_x + 2, paw_y, "o")
        put(cells, paw_x + 4, paw_y, "o")




def flat_poses() -> list[dict]:
    return [
        {"hip": leg["hip"], "far": leg["far"], "swing": 0, "lift": 0} for leg in LEGS
    ]


def cycle_poses(phase: float) -> list[dict]:
    poses = []
    for leg in LEGS:
        angle = phase + leg["phase"]
        poses.append(
            {
                "hip": leg["hip"],
                "far": leg["far"],
                "swing": round(3 * math.sin(angle)),
                "lift": max(0, round(2 * math.cos(angle))),
            }
        )
    return poses


def add_face_detail(cells: list[list[str]], dy: int = 0) -> None:
    """Things the old 24x20 frame had no room for.

    Coordinates are read off the upscaled grid, not guessed: the ears sit at
    rows 2-3 (x30-35 and x38-43), the eye is iris x36-37 plus pupil x38-39 on
    rows 8-9, and the nose is x42-45 on rows 10-11.
    """
    # Inner ear, inside each triangle rather than on the brow between them.
    for x0 in (31, 40):
        for x in (x0, x0 + 1):
            for y in (2, 3):
                if cells[y + dy][x] == "B":
                    cells[y + dy][x] = "p"
    # A 2x2 pupil with one light pixel is the difference between an eye and a
    # dark smudge.
    put(cells, 38, 8 + dy, "L")
    # Brow: one darker row above the eye gives it a top edge, so the eye reads
    # as set into the skull instead of painted on.
    for x in range(36, 40):
        if cells[7 + dy][x] == "B":
            cells[7 + dy][x] = "D"




def apply_markings(cells: list[list[str]], grid: str, dy: int = 0) -> None:
    """Overlay a coat's marking map, in place.

    Only `B` and `D` are replaced, so a stripe never lands on an eye, a nose or
    the pale chest -- those are anatomy, not pattern. `D` becomes `N` so a
    marking in shadow stays in shadow.
    """
    for y, row in enumerate(upscale2x(parse(grid))):
        for x, char in enumerate(row):
            if char != "M":
                continue
            ty = y + dy
            if not (0 <= ty < FRAME_H and 0 <= x < FRAME_W):
                continue
            if cells[ty][x] == "B":
                cells[ty][x] = "M"
            elif cells[ty][x] == "D":
                cells[ty][x] = "N"


def frame(torso: str, poses: list[dict], coat: str, torso_dy: int = 0) -> list[list[str]]:
    """`torso_dy` sinks the body a pixel without lifting the paws, which is all
    an idle breath needs to be."""
    cells = blank()
    for y, row in enumerate(upscale2x(parse(torso))):
        for x, char in enumerate(row):
            if char != ".":
                put(cells, x, y + torso_dy, char)
    # Far legs first so the near pair paints over them.
    for pose in sorted(poses, key=lambda p: not p["far"]):
        draw_leg(
            cells,
            pose["hip"],
            pose["swing"],
            pose["lift"],
            pose["far"],
            LEG_TOP + torso_dy,
        )
    apply_markings(cells, MARKINGS[coat], torso_dy)
    add_face_detail(cells, torso_dy)
    return cells


def full_frame(grid: str, coat: str) -> list[list[str]]:
    """Parse a whole hand-drawn 24x20 pose, legs included."""
    cells = upscale2x(parse(grid))
    # The airborne poses have their own geometry, so the standing marking map
    # would land in the wrong places. A single flank patch keeps the coat
    # recognisable without pretending to track the pose.
    for y in range(18, 24):
        for x in range(12, 24):
            if cells[y][x] == "B":
                cells[y][x] = "M"
    return cells


def to_image(cells: list[list[str]], coat: str) -> Image.Image:
    palette = COATS[coat]
    img = Image.new("RGBA", (FRAME_W, FRAME_H), (0, 0, 0, 0))
    px = img.load()
    for y, row in enumerate(cells):
        for x, char in enumerate(row):
            px[x, y] = palette[char]
    return img


def build_frames(coat: str) -> dict[str, list[Image.Image]]:
    idle = [
        to_image(frame(TORSO, flat_poses(), coat), coat),
        to_image(frame(TORSO, flat_poses(), coat, torso_dy=2), coat),
    ]
    run = [
        to_image(frame(TORSO, cycle_poses(i / 6.0 * 2 * math.pi), coat), coat)
        for i in range(6)
    ]
    jump = [
        to_image(full_frame(RISE, coat), coat),
        to_image(full_frame(FALL, coat), coat),
    ]
    return {"idle": idle, "run": run, "jump": jump}


def inspect(img: Image.Image, scale: int = 18) -> Image.Image:
    """Blow a frame up on a dark background with a pixel grid, for eyeballing."""
    w, h = img.size
    canvas = Image.new("RGBA", (w * scale, h * scale), (18, 18, 20, 255))
    canvas.alpha_composite(img.resize((w * scale, h * scale), Image.NEAREST))
    draw = ImageDraw.Draw(canvas)
    for x in range(w + 1):
        tone = (90, 90, 110, 255) if x % 4 == 0 else (45, 45, 55, 255)
        draw.line([(x * scale, 0), (x * scale, h * scale)], fill=tone)
    for y in range(h + 1):
        tone = (90, 90, 110, 255) if y % 4 == 0 else (45, 45, 55, 255)
        draw.line([(0, y * scale), (w * scale, y * scale)], fill=tone)
    return canvas


# Frame order on the sheet; actors/cat/cat.tscn slices it with these indices.
SHEET_ORDER = [("idle", 2), ("run", 6), ("jump", 2)]


def main() -> int:
    order = [(name, i) for name, count in SHEET_ORDER for i in range(count)]

    for coat in COATS:
        frames = build_frames(coat)
        out = ROOT / "art" / "cat_frames" / coat
        out.mkdir(parents=True, exist_ok=True)
        sheet = Image.new("RGBA", (FRAME_W * len(order), FRAME_H), (0, 0, 0, 0))
        for index, (name, i) in enumerate(order):
            img = frames[name][i]
            sheet.alpha_composite(img, (index * FRAME_W, 0))
            img.save(out / f"{name}_{i}.png")
        sheet.save(ROOT / "actors" / "cat" / f"cat_sprite_{coat}.png")

        inspect(sheet, 8).convert("RGB").save(out / "preview_sheet.png")
        inspect(frames["idle"][0]).convert("RGB").save(out / "preview_grid.png")
        strip = Image.new("RGBA", (FRAME_W * 6, FRAME_H), (18, 18, 20, 255))
        for i, img in enumerate(frames["run"]):
            strip.alpha_composite(img, (i * FRAME_W, 0))
        strip.resize((FRAME_W * 6 * 5, FRAME_H * 5), Image.NEAREST).convert("RGB").save(
            out / "preview_run.png"
        )
        print(
            f"wrote cat_sprite_{coat}.png "
            f"({len(order)} frames, {sheet.size[0]}x{sheet.size[1]})"
        )
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
