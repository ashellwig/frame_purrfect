"""Shared raster helpers for the hand-authored pixel art in `tools/`.

The game is monochrome: the terrain is black filled with a white outline, so
sprites are white shapes with black detail, which read cleanly against it.

    .  transparent      W  white (near side / fill)
    g  grey (far legs)  #  black (outline, eye, nose)
"""

from __future__ import annotations

from PIL import Image, ImageDraw

PALETTE = {
    ".": (0, 0, 0, 0),
    "W": (255, 255, 255, 255),
    "g": (150, 150, 158, 255),
    "#": (0, 0, 0, 255),
}

NEIGHBOURS_8 = [
    (dx, dy) for dx in (-1, 0, 1) for dy in (-1, 0, 1) if (dx, dy) != (0, 0)
]


def parse(grid: str, width: int) -> list[list[str]]:
    rows = grid.split("\n")
    for y, row in enumerate(rows):
        if len(row) != width:
            raise ValueError(f"row {y} is {len(row)} wide, expected {width}: {row!r}")
    return [list(row) for row in rows]


def blank(width: int, height: int) -> list[list[str]]:
    return [["." for _ in range(width)] for _ in range(height)]


def put(cells: list[list[str]], x: int, y: int, char: str) -> None:
    if 0 <= y < len(cells) and 0 <= x < len(cells[0]):
        cells[y][x] = char


def fill_ranges(cells: list[list[str]], spans: dict[int, list[tuple[int, int]]]) -> None:
    """Paint white from {row: [(x0, x1), ...]} spans. Describing a shape by its
    scanlines is far less error-prone than counting dots in an ASCII block."""
    for y, row_spans in spans.items():
        for x0, x1 in row_spans:
            for x in range(x0, x1 + 1):
                put(cells, x, y, "W")


def outline(cells: list[list[str]]) -> None:
    """Wrap the filled shape in a 1 px black border, in place.

    The collectibles (fish, heart) are drawn this way: white fill, black
    outline. On the black background the outline itself is invisible, but
    it keeps concave details legible where the shape folds back on itself.
    """
    height, width = len(cells), len(cells[0])
    edge = []
    for y in range(height):
        for x in range(width):
            if cells[y][x] != ".":
                continue
            if any(
                0 <= x + dx < width
                and 0 <= y + dy < height
                and cells[y + dy][x + dx] == "W"
                for dx, dy in NEIGHBOURS_8
            ):
                edge.append((x, y))
    for x, y in edge:
        cells[y][x] = "#"


def to_image(cells: list[list[str]]) -> Image.Image:
    img = Image.new("RGBA", (len(cells[0]), len(cells)), (0, 0, 0, 0))
    px = img.load()
    for y, row in enumerate(cells):
        for x, char in enumerate(row):
            px[x, y] = PALETTE[char]
    return img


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
