#!/usr/bin/env python3
"""Build the iOS app icon set and the launch screen image.

Run from the project root, after tools/make_icon.py:

    python3 -I tools/make_ios_assets.py

Writes every icon size the iOS export preset asks for, under `ios/icons/`,
plus the launch screen at `ios/launch_screen@2x.png` and `@3x.png`. Both live
under `ios/`, which carries its own `.gdignore`, because the export preset's
icon and storyboard fields are read straight off disk by path when Godot
assembles the Xcode project -- the running game never loads these as
resources, so there is no reason to pack them into every export's .pck and
grow every build, including the desktop ones nobody installs on a phone.

iOS, unlike macOS, wants a flat, fully opaque square with no rounded corners
and no alpha: the OS applies its own corner mask at every size, and the App
Store's own validation can outright refuse a 1024 icon that still has one. So
this is not icon.png resized -- it is the same cat, on a plain slate square,
no rim, no rounding, no transparency anywhere.

Downscaling uses Lanczos, not the nearest-neighbour rule the rest of the art
follows: that rule is for gameplay pixel art meant to be seen edge-on, and a
chunky "fat pixel" mascot shrunk to a 40x40 notification badge with no
blending at all reads as noise, not a cat. A plain smooth resize is the
standard, correct choice for icons at this range of sizes, on every platform.
"""

import sys
from pathlib import Path

from PIL import Image

sys.path.insert(0, str(Path(__file__).resolve().parent))

import make_icon  # noqa: E402

ROOT = Path(__file__).resolve().parent.parent
OUT = ROOT / "ios"


def flat_icon(size: int) -> Image.Image:
    """The cat on a plain, fully opaque slate square -- no rim, no rounding."""
    icon = Image.new("RGB", (size, size), make_icon.BACKGROUND[:3])
    cat = make_icon.cat_sprite(make_icon.CAT_SCALE * size // make_icon.SIZE)
    if cat.width > size or cat.height > size:
        cat = cat.resize(
            (min(cat.width, size), min(cat.height, size)), Image.LANCZOS
        )
    x = (size - cat.width) // 2
    y = (size - cat.height) // 2 + 8 * size // make_icon.SIZE
    icon.paste(cat, (x, y), cat)
    return icon


# field name -> pixel size, straight from the iOS export preset's Icons tab.
ICON_FIELDS = {
    "icon_1024x1024": 1024,
    "app_store_1024x1024": 1024,
    "settings_58x58": 58,
    "settings_87x87": 87,
    "notification_40x40": 40,
    "notification_60x60": 60,
    "notification_76x76": 76,
    "notification_114x114": 114,
    "spotlight_80x80": 80,
    "spotlight_120x120": 120,
    "iphone_120x120": 120,
    "iphone_180x180": 180,
    "ipad_167x167": 167,
    "ipad_152x152": 152,
    "ios_128x128": 128,
    "ios_192x192": 192,
    "ios_136x136": 136,
}


def build_icons() -> dict[str, str]:
    """Write one file per unique size, return {field name: res:// path}."""
    icons_dir = OUT / "icons"
    icons_dir.mkdir(parents=True, exist_ok=True)

    sizes = sorted(set(ICON_FIELDS.values()))
    master = flat_icon(1024)
    paths: dict[int, Path] = {}
    for size in sizes:
        path = icons_dir / f"icon_{size}.png"
        img = master if size == 1024 else master.resize((size, size), Image.LANCZOS)
        img.save(path)
        paths[size] = path
        print(f"wrote {path.relative_to(ROOT)} ({size}x{size})")

    return {
        field: f"res://{paths[size].relative_to(ROOT)}"
        for field, size in ICON_FIELDS.items()
    }


# The cat alone, no backing plate: the launch screen's own slate background
# colour (set separately in the export preset) does that job, so a second
# plate here would double up as a box within a box.
#
# Sized as a modest centred logo, not reused from the icon's own scale -- the
# icon fills a square tile meant to be looked at closely; this sits on a full
# phone screen, where the icon's scale would overflow past the bottom edge.
# 9x puts the cat about 360 px (120 pt) tall at @3x, roughly a third of an
# iPhone's landscape height; 6x keeps @2x at the same point size, as a correct
# @2x/@3x pair must.
LAUNCH_SCALE = {"@2x": 6, "@3x": 9}


def build_launch_screen() -> dict[str, str]:
    paths: dict[str, str] = {}
    for suffix, scale in LAUNCH_SCALE.items():
        cat = make_icon.cat_sprite(scale)
        img = Image.new("RGBA", cat.size, (0, 0, 0, 0))
        img.alpha_composite(cat)
        path = OUT / f"launch_screen{suffix}.png"
        img.save(path)
        paths[suffix] = f"res://{path.relative_to(ROOT)}"
        print(f"wrote {path.relative_to(ROOT)} ({img.size[0]}x{img.size[1]})")
    return paths


def main() -> None:
    icons = build_icons()
    launch = build_launch_screen()
    print()
    print("export_presets.cfg fields to set on the iOS preset:")
    for field, path in icons.items():
        print(f'  icons/{field}="{path}"')
    print(f'  storyboard/custom_image@2x="{launch["@2x"]}"')
    print(f'  storyboard/custom_image@3x="{launch["@3x"]}"')
    print('  storyboard/use_custom_bg_color=true')
    print(
        "  storyboard/custom_bg_color=Color(%.4f, %.4f, %.4f, 1)"
        % tuple(c / 255 for c in make_icon.BACKGROUND[:3])
    )


if __name__ == "__main__":
    main()
