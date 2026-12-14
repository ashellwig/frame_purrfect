#!/usr/bin/env python3
"""Draw the cat sprite sheet at the game's native resolution.

Run from the project root:

    python3 -I tools/draw_cat.py

Writes:
  * `cat_sprite.png`            -- the sheet the game imports (10 frames)
  * `art/cat_frames/<name>.png` -- one file per frame, for Pixelorama
  * `art/cat_frames/preview_*`  -- blown-up previews for eyeballing

Frames are 24x20 with the paws on the bottom row, so `cat.tscn` shows them at
scale 1.0 with the sprite offset 10 px above the body origin.

The palette is monochrome to match the tileset -- the terrain is black filled
with a white outline, so a white cat with black facial details reads cleanly
against it:

    .  transparent      W  white (near side)
    g  grey (far legs)  #  black (eye, nose)

The torso is hand-placed ASCII because a 20 px animal lives or dies by its
silhouette. At this size what makes it read as a cat rather than a dog is the
tail: upright with a forward hook at the tip, instead of curled over the back.
The ears are tall triangles and the face is flat -- no protruding muzzle.

The legs are generated per frame from a walk-cycle phase, which is what makes
the run read as motion rather than as four static posts.
"""

from __future__ import annotations

import math
from pathlib import Path

from PIL import Image, ImageDraw

ROOT = Path(__file__).resolve().parent.parent

FRAME_W = 24
FRAME_H = 20
LEG_TOP = 15  # first row the legs occupy

PALETTE = {
    ".": (0, 0, 0, 0),
    "W": (255, 255, 255, 255),
    "g": (150, 150, 158, 255),
    "#": (0, 0, 0, 255),
}

# Rows 0-14: ears, head, upright hooked tail and torso, facing right.
TORSO = """\
.................W...W..
....WW...........WW.WW..
..WWWW..........WWW.WWW.
..WW............WWWWWWW.
..WW............WWWWWWW.
..WW............WWW#WWW.
..WW............WWWWWW#.
..WWW...........WWWWWWW.
..WWWWWWWWWWWWWWWWWWWW..
...WWWWWWWWWWWWWWWWWWW..
...WWWWWWWWWWWWWWWWWWW..
....WWWWWWWWWWWWWWWWW...
....WWWWWWWWWWWWWWWWW...
....WWWWWWWWWWWWWWWW....
.....WWWWWWWWWWWWWWW....\
"""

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
..................W..W..
.................WW.WW..
.................WWWWW..
...WW...........WWWWWWW.
.WWW............WWWW#WWW
.WW.............WWWWWWW#
..WW...........WWWWWWWW.
...WW.......WWWWWWW.....
....WW...WWWWWWWWWW.....
......WWWWWWWWWWWWW.....
....WWWWWWWWWWWWWgg.....
....WWWWWWWWWWW...gWW...
....WWWWWWWW.......gWW..
....WggWW............WW.
...WWg..................
..WWg...................
.WW.....................
........................
........................\
"""

# Braced to land: body level, all four legs reaching down, tail up.
FALL = """\
........................
........................
...WW...................
..WWW.............W..W..
..WW.............WW.WW..
..WW.............WWWWW..
...WW...........WWWWWWW.
....WWW.........WWWW#WWW
....WWWWWWW.....WWWWWWW#
....WWWWWWWWWWW..WWWWWW.
....WWWWWWWWWWWWWWWWWW..
....WWWWWWWWWWWWWW......
......ggWWWWWWWWWW......
....WWg....WWWWWgg......
...WW..........WWgWW....
..................gWW...
...................WW...
........................
........................
........................\
"""

# Each leg is (hip_x, phase_offset). Hind pair on the left, front pair on the
# right; a trot moves the near front leg with the far hind leg, so those share
# a phase.
LEGS = [
    {"hip": 9, "far": True, "phase": 0.0},  # hind, far side
    {"hip": 5, "far": False, "phase": math.pi},  # hind, near side
    {"hip": 14, "far": True, "phase": math.pi},  # front, far side
    {"hip": 17, "far": False, "phase": 0.0},  # front, near side
]


def parse(grid: str) -> list[list[str]]:
    rows = grid.split("\n")
    for y, row in enumerate(rows):
        if len(row) != FRAME_W:
            raise ValueError(f"row {y} is {len(row)} wide, expected {FRAME_W}: {row!r}")
    return [list(row) for row in rows]


def blank() -> list[list[str]]:
    return [["." for _ in range(FRAME_W)] for _ in range(FRAME_H)]


def put(cells: list[list[str]], x: int, y: int, char: str) -> None:
    if 0 <= x < FRAME_W and 0 <= y < FRAME_H:
        cells[y][x] = char


def draw_leg(
    cells: list[list[str]], hip_x: int, swing: int, lift: int, far: bool, top: int
) -> None:
    """Draw one 2 px limb from the hip down to a 3 px paw.

    `swing` shifts the paw forward (+) or back (-); `lift` raises it off the
    ground so a leg mid-stride does not look planted.
    """
    char = "g" if far else "W"
    paw_y = FRAME_H - 1 - lift
    span = paw_y - top
    # Never let a limb slope past 1:1 -- a lifted leg has little height left to
    # travel in, and an unclamped swing turns it into a horizontal bar.
    swing = max(-span, min(span, swing))
    for step in range(span + 1):
        t = step / span if span else 0.0
        x = hip_x + round(swing * t)
        put(cells, x, top + step, char)
        put(cells, x + 1, top + step, char)
    paw_x = hip_x + swing
    for dx in range(3):
        put(cells, paw_x + dx, paw_y, char)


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


def frame(torso: str, poses: list[dict], torso_dy: int = 0) -> list[list[str]]:
    """`torso_dy` sinks the body a pixel without lifting the paws, which is all
    an idle breath needs to be."""
    cells = blank()
    for y, row in enumerate(parse(torso)):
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
    return cells


def full_frame(grid: str) -> list[list[str]]:
    """Parse a whole hand-drawn 24x20 pose, legs included."""
    cells = parse(grid)
    if len(cells) != FRAME_H:
        raise ValueError(f"frame is {len(cells)} tall, expected {FRAME_H}")
    return cells


def to_image(cells: list[list[str]]) -> Image.Image:
    img = Image.new("RGBA", (FRAME_W, FRAME_H), (0, 0, 0, 0))
    px = img.load()
    for y, row in enumerate(cells):
        for x, char in enumerate(row):
            px[x, y] = PALETTE[char]
    return img


def build_frames() -> dict[str, list[Image.Image]]:
    idle = [
        to_image(frame(TORSO, flat_poses())),
        to_image(frame(TORSO, flat_poses(), torso_dy=1)),
    ]

    run = [to_image(frame(TORSO, cycle_poses(i / 6.0 * 2 * math.pi))) for i in range(6)]

    jump = [to_image(full_frame(RISE)), to_image(full_frame(FALL))]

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


# Frame order on the sheet; cat.tscn slices it with these indices.
SHEET_ORDER = [("idle", 2), ("run", 6), ("jump", 2)]


def main() -> int:
    frames = build_frames()
    order = [(name, i) for name, count in SHEET_ORDER for i in range(count)]

    out = ROOT / "art" / "cat_frames"
    out.mkdir(parents=True, exist_ok=True)
    sheet = Image.new("RGBA", (FRAME_W * len(order), FRAME_H), (0, 0, 0, 0))
    for index, (name, i) in enumerate(order):
        img = frames[name][i]
        sheet.alpha_composite(img, (index * FRAME_W, 0))
        img.save(out / f"{name}_{i}.png")
    sheet.save(ROOT / "cat_sprite.png")

    inspect(sheet, 8).convert("RGB").save(out / "preview_sheet.png")
    inspect(frames["idle"][0]).convert("RGB").save(out / "preview_grid.png")
    strip = Image.new("RGBA", (FRAME_W * 6, FRAME_H), (18, 18, 20, 255))
    for i, img in enumerate(frames["run"]):
        strip.alpha_composite(img, (i * FRAME_W, 0))
    strip.resize((FRAME_W * 6 * 5, FRAME_H * 5), Image.NEAREST).convert("RGB").save(
        out / "preview_run.png"
    )

    print(f"wrote cat_sprite.png ({len(order)} frames, {sheet.size[0]}x{sheet.size[1]})")
    for name, count in SHEET_ORDER:
        print(f"  {name}: {count} frames")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
