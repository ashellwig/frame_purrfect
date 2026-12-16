#!/usr/bin/env python3
"""Build icon.png: the orange tabby's idle frame on the game's slate colours.

Run from the project root:

    python3 -I tools/make_icon.py

The sprite is 48x40 and is scaled by a whole number (10x) with nearest-neighbour
only, so the pixel art stays exact; anything smoother turns it to mush. The
colours are the tileset's own (its two dominant slates and the rim light), so
the icon looks like it came out of the game.
"""

from pathlib import Path

from PIL import Image, ImageDraw

ROOT = Path(__file__).resolve().parent.parent

SIZE = 512
SCALE = 10
FRAME = (0, 0, 48, 40)  # idle, frame 0 of the sheet

BACKGROUND = (38, 40, 54, 255)
RIM = (120, 128, 150, 255)
RADIUS = 104
RIM_WIDTH = 8


def main() -> None:
    sheet = Image.open(ROOT / "actors/cat/cat_sprite_orange_tabby.png").convert("RGBA")
    cat = sheet.crop(FRAME)
    cat = cat.resize((cat.width * SCALE, cat.height * SCALE), Image.NEAREST)

    # Draw big and shrink for smooth corners; only the frame is anti-aliased,
    # never the cat.
    ss = 4
    plate = Image.new("RGBA", (SIZE * ss, SIZE * ss), (0, 0, 0, 0))
    draw = ImageDraw.Draw(plate)
    box = (0, 0, SIZE * ss - 1, SIZE * ss - 1)
    draw.rounded_rectangle(box, RADIUS * ss, fill=RIM)
    inset = RIM_WIDTH * ss
    draw.rounded_rectangle(
        (inset, inset, SIZE * ss - 1 - inset, SIZE * ss - 1 - inset),
        (RADIUS - RIM_WIDTH) * ss,
        fill=BACKGROUND,
    )
    icon = plate.resize((SIZE, SIZE), Image.LANCZOS)

    x = (SIZE - cat.width) // 2
    y = (SIZE - cat.height) // 2 + 8  # a touch low: the tail is tall, the paws are not
    icon.alpha_composite(cat, (x, y))
    icon.save(ROOT / "icon.png")
    print(f"wrote icon.png ({SIZE}x{SIZE})")


if __name__ == "__main__":
    main()
