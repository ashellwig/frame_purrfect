#!/usr/bin/env python3
"""Build icon.png: the orange tabby's idle frame on the game's slate colours.

Run from the project root:

    python3 -I tools/make_icon.py

The sprite is 48x40 and is scaled by a whole number (20x) with nearest-neighbour
only, so the pixel art stays exact; anything smoother turns it to mush. The
colours are the tileset's own (its two dominant slates and the rim light), so
the icon looks like it came out of the game.

1024x1024, not 512: that is Apple's own recommended master size for both iOS
and macOS app icons, and `tools/make_ios_assets.py` downsamples this same file
for every smaller iOS icon slot, so there is exactly one master to keep an eye
on. `make_background_plate()` and `CAT_SCALE` are exported for that script to
reuse, so the launch screen's cat and the icon's cat are the same artwork at
the same relative size, not two independent crops that could drift apart.
"""

from pathlib import Path

from PIL import Image, ImageDraw

ROOT = Path(__file__).resolve().parent.parent

SIZE = 1024
CAT_SCALE = 20
FRAME = (0, 0, 48, 40)  # idle, frame 0 of the sheet

BACKGROUND = (38, 40, 54, 255)
RIM = (120, 128, 150, 255)
RADIUS = 208
RIM_WIDTH = 16


def cat_sprite(scale: int = CAT_SCALE) -> Image.Image:
    """The idle-frame tabby, scaled by a whole number with nearest-neighbour."""
    sheet = Image.open(ROOT / "actors/cat/cat_sprite_orange_tabby.png").convert("RGBA")
    cat = sheet.crop(FRAME)
    return cat.resize((cat.width * scale, cat.height * scale), Image.NEAREST)


def background_plate(size: int) -> Image.Image:
    """The rounded slate-on-rim square the app icon's cat sits on, at `size`."""
    # Draw big and shrink for smooth corners; only the frame is anti-aliased,
    # never the cat, and never the launch screen (which has no corners to
    # smooth -- it is a full screen, not a tile).
    ss = 4
    plate = Image.new("RGBA", (size * ss, size * ss), (0, 0, 0, 0))
    draw = ImageDraw.Draw(plate)
    radius = RADIUS * size // SIZE
    rim_width = RIM_WIDTH * size // SIZE
    box = (0, 0, size * ss - 1, size * ss - 1)
    draw.rounded_rectangle(box, radius * ss, fill=RIM)
    inset = rim_width * ss
    draw.rounded_rectangle(
        (inset, inset, size * ss - 1 - inset, size * ss - 1 - inset),
        (radius - rim_width) * ss,
        fill=BACKGROUND,
    )
    return plate.resize((size, size), Image.LANCZOS)


def build(size: int = SIZE) -> Image.Image:
    icon = background_plate(size)
    cat = cat_sprite(CAT_SCALE * size // SIZE)
    x = (size - cat.width) // 2
    y = (size - cat.height) // 2 + 8 * size // SIZE  # a touch low: the tail is
    icon.alpha_composite(cat, (x, y))  # tall, the paws are not
    return icon


def main() -> None:
    icon = build(SIZE)
    icon.save(ROOT / "icon.png")
    print(f"wrote icon.png ({SIZE}x{SIZE})")


if __name__ == "__main__":
    main()
