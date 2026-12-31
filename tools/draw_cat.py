#!/usr/bin/env python3
"""Build the two playable 48×40 cat sprites and their editor previews.

Ichigo informs the tabby's warm cream muzzle, tufted tail and red bandana.
Ringduva informs the tortie's rounded cheeks, long tail and teal scarf.
Run with python3 -I tools/draw_cat.py from the project root.
"""

from pathlib import Path
import sys

from PIL import Image, ImageDraw

sys.path.insert(0, str(Path(__file__).resolve().parent))
from coats import COATS, DEFAULT_COAT  # noqa: E402

ROOT = Path(__file__).resolve().parent.parent
FRAME_W = 48
FRAME_H = 40
SHEET_ORDER = {"idle": 2, "run": 6, "jump": 2}

# Near hind, near front, far hind, far front paw positions for each frame.
RUN_PAWS = (
    ((8, 38), (37, 38), (20, 36), (27, 35)),
    ((13, 39), (33, 39), (17, 34), (31, 34)),
    ((18, 38), (28, 37), (12, 37), (36, 37)),
    ((21, 35), (27, 34), (8, 38), (38, 39)),
    ((16, 34), (32, 34), (12, 39), (34, 39)),
    ((11, 36), (37, 36), (17, 38), (29, 38)),
)
IDLE_PAWS = ((14, 39), (34, 39), (18, 38), (29, 38))
JUMP_PAWS = (
    ((8, 36), (43, 27), (16, 35), (39, 30)),
    ((13, 37), (36, 39), (21, 34), (31, 37)),
)


def cat_frame(coat: str, animation: str, index: int) -> Image.Image:
    img = Image.new("RGBA", (FRAME_W, FRAME_H))
    draw = ImageDraw.Draw(img)
    colors = COATS[coat]
    tabby = coat == DEFAULT_COAT
    ink, fur, shade, cream, mark = (colors[key] for key in ("o", "B", "D", "L", "M"))
    highlight = "#ffae5b" if tabby else "#9a766c"
    scarf = "#db423f" if tabby else "#309f99"
    scarf_light = "#ff7761" if tabby else "#6ad2bc"
    scarf_shade = "#963039" if tabby else "#256064"

    lift = {
        "idle": (0, -1),
        "run": (1, 0, 1, 3, 2, 1),
        "jump": (5, 1),
    }[animation][index]
    paws = {"idle": (IDLE_PAWS,) * 2, "run": RUN_PAWS, "jump": JUMP_PAWS}[animation][index]
    rump = 25 - lift // 2
    shoulder = 24 - lift
    head = 13 - lift

    # Tail and far-side legs sit behind the torso.
    tail_tip = 12 + (index % 3) if tabby else 20 + (index % 3)
    if animation == "jump" and index == 0:
        tail_tip = 25
    tail = [(13, rump + 1), (8, rump), (4, tail_tip + 5), (5, tail_tip)]
    draw.line(tail, fill=ink, width=8, joint="curve")
    draw.ellipse((1, tail_tip - 4, 9, tail_tip + 4), fill=ink)
    draw.line(tail, fill=shade, width=6, joint="curve")
    draw.ellipse((2, tail_tip - 3, 8, tail_tip + 3), fill=mark if tabby else fur)
    draw.line([(6, tail_tip + 3), (8, tail_tip + 7)], fill=highlight, width=2)

    def leg(hip: tuple[int, int], paw: tuple[int, int], near: bool) -> None:
        x, y = paw
        draw.line([hip, (x - 1, y - 2)], fill=ink, width=7)
        draw.line([hip, (x - 1, y - 2)], fill=fur if near else shade, width=5)
        draw.rounded_rectangle((x - 4, y - 5, x + 2, y), radius=2, fill=ink)
        draw.rounded_rectangle(
            (x - 3, y - 4, x + 1, y - 1), radius=1, fill=cream if near else highlight
        )
        draw.point((x, y - 1), fill=shade)

    leg((17, rump + 3), paws[2], False)
    leg((29, shoulder + 3), paws[3], False)
    back = [(8, rump), (11, rump - 5), (21, rump - 6), (31, shoulder - 7),
            (37, shoulder - 3), (37, shoulder + 6), (30, shoulder + 10),
            (17, rump + 9), (10, rump + 6)]
    draw.polygon(back, fill=shade, outline=ink)
    draw.polygon([(10, rump), (13, rump - 4), (21, rump - 5), (32, shoulder - 6),
                  (35, shoulder), (30, shoulder + 5), (19, rump + 5),
                  (12, rump + 4)], fill=fur)
    draw.line([(13, rump - 4), (21, rump - 5), (29, shoulder - 5)], fill=highlight)
    if tabby:
        for x, y in ((15, rump - 4), (20, rump - 5), (25, shoulder - 4)):
            draw.polygon([(x, y), (x + 3, y), (x + 2, y + 4), (x + 1, y + 6)], fill=mark)
    else:
        draw.polygon([(10, rump - 1), (14, rump - 4), (18, rump - 3), (18, rump),
                      (15, rump + 3), (12, rump + 3)], fill=mark)
        draw.polygon([(21, rump + 2), (24, shoulder), (28, shoulder + 1),
                      (29, shoulder + 5), (25, shoulder + 7), (22, rump + 6)], fill=mark)
        draw.point((20, rump), fill=highlight)
    leg((13, rump + 4), paws[0], True)
    leg((32, shoulder + 4), paws[1], True)

    # The scarf crosses the chest and its loose corner follows the movement.
    streamer = 3 if animation != "idle" else 0
    draw.polygon([(27, shoulder - 4), (37, shoulder - 3), (38, shoulder + 1),
                  (33, shoulder + 7), (28, shoulder + 4),
                  (23 - streamer, shoulder + 4 - streamer), (27, shoulder)], fill=scarf_shade,
                 outline=ink)
    draw.polygon([(28, shoulder - 2), (37, shoulder - 1), (33, shoulder + 5),
                  (30, shoulder + 3)], fill=scarf)
    draw.line([(29, shoulder + 1), (34, shoulder + 2), (36, shoulder)], fill=scarf_light)
    draw.point((33, shoulder + 4), fill=cream)

    # Large ears, wide cheeks and a short muzzle keep the pet-inspired head feline.
    face = [(23, head + 2), (23, head - 7), (25, head - 9),
            (31, head - 4), (36, head - 4), (42, head - 9), (44, head - 7),
            (43, head + 1), (46, head + 5), (46, head + 9), (42, head + 13),
            (33, head + 14), (27, head + 11), (23, head + 7), (21, head + 6)]
    draw.polygon(face, fill=fur, outline=ink)
    draw.polygon([(24, head + 2), (24, head - 6), (26, head - 6),
                  (30, head - 2), (27, head)], fill=highlight)
    draw.polygon([(39, head - 2), (42, head - 6), (42, head - 2)], fill=colors["p"])
    draw.polygon([(25, head - 5), (28, head - 2), (25, head)], fill=colors["p"])
    draw.line([(31, head - 3), (36, head - 3), (39, head - 1)], fill=highlight)
    if tabby:
        for x in (32, 36, 40):
            draw.line([(x, head - 2), (x - 1, head + 1)], fill=mark)
        draw.line([(24, head + 3), (28, head + 4)], fill=mark, width=2)
    else:
        draw.polygon([(29, head - 3), (33, head - 3), (34, head),
                      (31, head + 2), (28, head + 1), (26, head + 3)], fill=mark)
        draw.line([(40, head + 4), (43, head + 5)], fill=mark, width=2)

    draw.polygon([(26, head + 7), (32, head + 8), (36, head + 6), (40, head + 7),
                  (43, head + 6), (45, head + 8), (43, head + 11), (40, head + 12),
                  (33, head + 13), (28, head + 10)], fill=cream)
    draw.line([(38, head + 10), (41, head + 10), (42, head + 9)], fill=shade)
    draw.rectangle((43, head + 7, 44, head + 8), fill=ink)
    draw.point((43, head + 7), fill=colors["p"])
    if animation == "idle" and index == 1:
        draw.line([(33, head + 5), (35, head + 6), (37, head + 5)], fill=ink)
    else:
        draw.rounded_rectangle((33, head + 3, 37, head + 7), radius=1, fill=ink)
        draw.point((36, head + 6), fill=colors["E"])
        draw.point((34, head + 4), fill="#fff1d8")
    draw.point((33, head + 10), fill=shade)
    draw.point((35, head + 11), fill=shade)
    return img


def inspect(img: Image.Image, scale: int) -> Image.Image:
    """Enlarge a frame on a 4 px grid for pixel editing."""
    width, height = img.size
    canvas = Image.new("RGBA", (width * scale, height * scale), "#1b1d25")
    canvas.alpha_composite(img.resize(canvas.size, Image.Resampling.NEAREST))
    draw = ImageDraw.Draw(canvas)
    for x in range(0, width, 4):
        draw.line((x * scale, 0, x * scale, canvas.height), fill="#454553")
    for y in range(0, height, 4):
        draw.line((0, y * scale, canvas.width, y * scale), fill="#454553")
    return canvas.convert("RGB")


def main() -> None:
    for coat in COATS:
        folder = ROOT / "art" / "cat_frames" / coat
        sheet = Image.new("RGBA", (FRAME_W * sum(SHEET_ORDER.values()), FRAME_H))
        column = 0
        for animation, count in SHEET_ORDER.items():
            for index in range(count):
                frame = cat_frame(coat, animation, index)
                frame.save(folder / f"{animation}_{index}.png")
                sheet.alpha_composite(frame, (column * FRAME_W, 0))
                column += 1

        sheet.save(ROOT / "actors" / "cat" / f"cat_sprite_{coat}.png")
        inspect(sheet, 8).save(folder / "preview_sheet.png")
        inspect(sheet.crop((0, 0, FRAME_W, FRAME_H)), 18).save(folder / "preview_grid.png")
        run = sheet.crop((2 * FRAME_W, 0, 8 * FRAME_W, FRAME_H))
        preview = Image.new("RGBA", run.size, "#1b1d25")
        preview.alpha_composite(run)
        preview.resize((run.width * 5, run.height * 5), Image.Resampling.NEAREST).convert(
            "RGB"
        ).save(folder / "preview_run.png")


if __name__ == "__main__":
    main()
