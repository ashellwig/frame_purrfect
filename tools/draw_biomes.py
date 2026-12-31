#!/usr/bin/env python3
"""Build biome backdrops and 32 px terrain atlases from the original tile masks."""

from pathlib import Path
from random import Random

from PIL import Image, ImageDraw

ROOT = Path(__file__).resolve().parent.parent
WIDTH, HEIGHT = 480, 270
ATLASES = ("tileset", "slopes", "slopes_flipped")

# Body, detail, walkable lip, glint, and side edges.
PALETTES = {
    "forest": ("#513b38", "#785042", "#7aad45", "#aed76a", "#846449"),
    "downtown": ("#3e3a51", "#796174", "#c99b85", "#f3c8a3", "#928092"),
    "ice": ("#306581", "#4e96a8", "#9ce2e4", "#e0ffff", "#65acc1"),
}


def terrain(source: Image.Image, biome: str, seed: int) -> Image.Image:
    """Keep mask sizes and alpha; distinguish the top lip from walls and undersides."""
    body, detail, lip, glint, edge = PALETTES[biome]
    image = Image.new("RGBA", (source.width * 2, source.height * 2))
    draw = ImageDraw.Draw(image)
    pixels = source.load()
    rng = Random(seed)
    tops = {
        (x, row): next((y for y in range(row, row + 16) if pixels[x, y][3]), row + 16)
        for row in range(0, source.height, 16)
        for x in range(source.width)
    }
    for y in range(source.height):
        for x in range(source.width):
            red, _, _, alpha = pixels[x, y]
            if not alpha:
                continue
            local_y = y % 16
            local_x = x % 16
            upper_edge = tops[x, y - local_y]
            below_lip = y - upper_edge
            has_lip = upper_edge // 16 == y // 16 and pixels[x, upper_edge][0] == 255
            color = body
            if red == 255:
                color = edge
                if has_lip and below_lip < 2:
                    color = glint if rng.randrange(4) == 0 else lip
            elif biome == "forest":
                if has_lip and below_lip < 4 and local_x % 5 != 0:
                    color = lip if rng.randrange(4) == 0 else edge
                elif rng.randrange(6) == 0:
                    color = detail
            elif biome == "downtown":
                if local_y in (5, 11) or ((local_x + (5 if local_y < 11 else 0)) % 8 == 0):
                    color = detail
            elif (local_x + 2 * local_y + x // 16) % 19 < 2 or rng.randrange(22) == 0:
                color = detail
            left, upper = x * 2, y * 2
            draw.rectangle((left, upper, left + 1, upper + 1), fill=color)
    return image


def sky(top: tuple[int, int, int], bottom: tuple[int, int, int]) -> Image.Image:
    image = Image.new("RGB", (WIDTH, HEIGHT))
    draw = ImageDraw.Draw(image)
    for y in range(0, HEIGHT, 3):
        blend = y / HEIGHT
        tone = tuple(round(a + (b - a) * blend) for a, b in zip(top, bottom))
        draw.rectangle((0, y, WIDTH, y + 2), fill=tone)
    return image


def forest() -> Image.Image:
    image = sky((35, 76, 75), (160, 177, 110))
    draw = ImageDraw.Draw(image)
    draw.ellipse((333, 25, 397, 89), fill="#b6b976")
    draw.polygon([(0, 106), (52, 76), (107, 128), (171, 91), (236, 132),
                  (316, 93), (361, 129), (421, 96), (480, 119), (480, 270), (0, 270)],
                 fill="#668c73")
    for seed, color, baseline, heights, spacing in (
        (21, "#567e67", 217, (42, 103), 12),
        (52, "#416e5d", 251, (51, 120), 17),
        (63, "#2b554d", 280, (45, 132), 22),
    ):
        rng = Random(seed)
        for x in range(-10, WIDTH + 18, spacing):
            height = rng.randint(*heights)
            y = baseline - height
            draw.rectangle((x - 2, y, x + 2, baseline), fill=color)
            for offset, breadth in ((0, 7), (height // 5, 11), (height * 2 // 5, 15)):
                draw.polygon([(x, y + offset), (x - breadth, y + offset + height // 2),
                              (x + breadth, y + offset + height // 2)], fill=color)
        if baseline < HEIGHT:
            draw.rectangle((0, baseline - 2, WIDTH, HEIGHT), fill=color)
    rng = Random(72)
    for _ in range(48):
        x, y = rng.randrange(WIDTH), rng.randrange(70, HEIGHT)
        draw.line((x, y, x + rng.randrange(1, 3), y), fill="#91a174")
    return image


def downtown() -> Image.Image:
    image = sky((48, 47, 80), (187, 122, 110))
    draw = ImageDraw.Draw(image)
    draw.ellipse((344, 59, 402, 117), fill="#d8987f")
    for x, y, length in ((16, 72, 88), (121, 105, 66), (265, 63, 58), (339, 122, 111)):
        draw.rectangle((x, y, x + length, y + 2), fill="#956e82")
        draw.rectangle((x + 13, y + 4, x + length - 9, y + 5), fill="#a77a89")

    rng = Random(67)
    for spacing, heights, shell, trim, window in (
        (20, (70, 138), "#6a5871", "#7d6478", "#aa7986"),
        (30, (63, 144), "#443e59", "#55506b", "#b28b80"),
    ):
        for x in range(-9, WIDTH, spacing):
            x += rng.randrange(-3, 4)
            width = rng.randrange(spacing - 4, spacing + 4)
            roof = HEIGHT - rng.randint(*heights)
            draw.rectangle((x, roof, x + width, HEIGHT), fill=shell)
            draw.rectangle((x - 1, roof, x + width + 1, roof + 2), fill=trim)
            draw.rectangle((x + 3, roof - 5, x + width - 7, roof - 1), fill=shell)
            if rng.randrange(3) == 0:
                draw.line((x + 7, roof - 4, x + 7, roof - 15), fill=trim)
                draw.point((x + 7, roof - 16), fill="#bd817f")
            for row in range(roof + 9, HEIGHT, 8):
                for column in range(x + 4, x + width - 2, 6):
                    draw.rectangle((column, row, column + 1, row + 2),
                                   fill=window if rng.randrange(3) == 0 else trim)
    return image


def ice() -> Image.Image:
    image = sky((23, 54, 81), (78, 128, 151))
    draw = ImageDraw.Draw(image)
    for offset, tone in ((0, "#325f80"), (5, "#3c778b"), (10, "#4e8992")):
        draw.line([(0, 63 + offset), (59, 55 + offset), (117, 30 + offset),
                   (162, 39 + offset), (206, 60 + offset), (263, 59 + offset),
                   (322, 37 + offset), (402, 24 + offset), (480, 37 + offset)],
                  fill=tone, width=3)
    rng = Random(49)
    for _ in range(61):
        x, y = rng.randrange(WIDTH), rng.randrange(4, 160)
        draw.point((x, y), fill=rng.choice(("#6ca1b3", "#83afb8", "#537c9a")))

    for x, y, width, slope in ((43, 105, 107, 18), (132, 62, 126, 39),
                               (244, 105, 106, -29), (340, 70, 108, -24),
                               (443, 96, 116, 28)):
        draw.polygon([(x - width, 220), (x, y), (x + width, 220)], fill="#4d7997")
        draw.polygon([(x, y), (x + width, 220), (x + slope, 220)], fill="#365e81")
        draw.polygon([(x - 35, y + 45), (x, y), (x + 39, y + 43),
                      (x + 13, y + 33), (x + 6, y + 51), (x - 9, y + 30)],
                     fill="#8ab0bd")
    draw.polygon([(0, 192), (47, 168), (102, 200), (167, 175), (220, 210),
                  (289, 180), (357, 203), (413, 173), (480, 196), (480, 270),
                  (0, 270)], fill="#43768f")
    draw.polygon([(0, 226), (81, 206), (136, 235), (208, 218), (291, 238),
                  (352, 214), (415, 233), (480, 216), (480, 270), (0, 270)],
                 fill="#336783")
    return image


def main() -> None:
    for name, background in (("forest", forest), ("downtown", downtown), ("ice", ice)):
        folder = ROOT / "art" / "biomes" / name
        folder.mkdir(parents=True, exist_ok=True)
        background().save(folder / "background.png")
        for seed, atlas in enumerate(ATLASES):
            with Image.open(ROOT / "art" / "source" / f"{atlas}.png") as source:
                terrain(source.convert("RGBA"), name, seed).save(folder / f"{atlas}.png")


if __name__ == "__main__":
    main()
