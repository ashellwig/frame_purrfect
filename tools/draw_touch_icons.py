#!/usr/bin/env python3
"""Draw the on-screen touch buttons for iOS/Android (and any desktop with a
touchscreen attached).

Run from the project root:

    python3 -I tools/draw_touch_icons.py

Writes `ui/touch/left.png`, `ui/touch/right.png`, `ui/touch/jump.png` and
`ui/touch/pause.png`, each 96x96, plus a combined preview at
`art/touch_icons_preview.png`.

Designed on a 24x24 logical grid and scaled 4x with nearest-neighbour, the same
technique `make_icon.py` uses for the app icon. Unlike that icon, these are NOT
supersampled for smooth corners: they render on top of the game *during play*,
so they follow the same no-anti-aliasing rule as every other in-game sprite.
Plain `ImageDraw` ellipse/polygon fills are hard-edged by default, which is
exactly what that rule wants.

A circular backing plate in the game's own slate colour (see `make_icon.py`),
at reduced alpha, keeps a button readable over bright and dark level art alike
without looking like a system control dropped on top of the pixel art.
"""

from __future__ import annotations

from pathlib import Path

from PIL import Image, ImageDraw

ROOT = Path(__file__).resolve().parent.parent

GRID = 24
SCALE = 4
SIZE = GRID * SCALE

BACKING = (38, 40, 54, 150)
GLYPH = (255, 255, 255, 255)
OUTLINE = (0, 0, 0, 255)

# Chevron tip and two flank points, per direction. Same triangle, three ways.
POINTS = {
    "up": [(12, 6), (18, 17), (6, 17)],
    "left": [(7, 12), (17, 5), (17, 19)],
    "right": [(17, 12), (7, 5), (7, 19)],
}

# The two bars of the universal pause glyph: (x0, y0, x1, y1) each.
PAUSE_BARS = [(7, 6, 10, 18), (14, 6, 17, 18)]


def _plate() -> tuple[Image.Image, ImageDraw.ImageDraw]:
    img = Image.new("RGBA", (GRID, GRID), (0, 0, 0, 0))
    draw = ImageDraw.Draw(img)
    draw.ellipse((0, 0, GRID - 1, GRID - 1), fill=BACKING)
    return img, draw


def build(direction: str) -> Image.Image:
    img, draw = _plate()
    draw.polygon(POINTS[direction], fill=GLYPH, outline=OUTLINE)
    return img.resize((SIZE, SIZE), Image.NEAREST)


def build_pause() -> Image.Image:
    img, draw = _plate()
    for box in PAUSE_BARS:
        draw.rectangle(box, fill=GLYPH, outline=OUTLINE)
    return img.resize((SIZE, SIZE), Image.NEAREST)


def inspect(images: dict[str, Image.Image], scale: int = 2) -> Image.Image:
    pad = 16
    w = sum(img.width for img in images.values()) + pad * (len(images) + 1)
    h = max(img.height for img in images.values()) + pad * 2
    canvas = Image.new("RGBA", (w, h), (18, 18, 20, 255))
    x = pad
    for img in images.values():
        canvas.alpha_composite(img, (x, pad))
        x += img.width + pad
    return canvas.resize((canvas.width * scale, canvas.height * scale), Image.NEAREST)


def main() -> int:
    out = ROOT / "ui" / "touch"
    out.mkdir(parents=True, exist_ok=True)
    images = {}
    for name, direction in [("left", "left"), ("right", "right"), ("jump", "up")]:
        img = build(direction)
        img.save(out / f"{name}.png")
        images[name] = img
        print(f"wrote ui/touch/{name}.png ({img.size[0]}x{img.size[1]})")
    images["pause"] = build_pause()
    images["pause"].save(out / "pause.png")
    print(f"wrote ui/touch/pause.png ({images['pause'].size[0]}x{images['pause'].size[1]})")

    art = ROOT / "art"
    art.mkdir(exist_ok=True)
    inspect(images).convert("RGB").save(art / "touch_icons_preview.png")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
