"""Coat palettes for the cat sprite.

The art used to be monochrome: a white silhouette against black terrain. Colour
changes that bargain, so the characters in the frame grids are now *semantic*
rather than literal -- they name a role (base, shadow, marking) and each coat
decides what colour that role is. One silhouette, several cats, and a change to
the anatomy lands on every coat at once.

    .  transparent        o  outline / mouth line
    B  base coat          D  base in shadow (belly, far side)
    L  light (chest, muzzle, paw tips)
    M  markings (tabby stripes, tortie patches)
    N  markings in shadow
    E  iris               p  nose and inner ear

`D` and `N` exist because a flat fill at 20 px reads as a sticker. One darker
tone along the underside is enough to suggest a body with a top and a bottom.
"""

from __future__ import annotations

# Dark enough to hold the shape against the textured terrain, but not pure
# black -- pure black outlines on a near-black background lose the silhouette
# entirely, which is the thing the outline is there to protect.
OUTLINE = (26, 20, 24, 255)

COATS: dict[str, dict[str, tuple[int, int, int, int]]] = {
    # Warm ginger, cream underside, darker ginger stripes. The classic.
    "orange_tabby": {
        ".": (0, 0, 0, 0),
        "o": OUTLINE,
        "B": (226, 138, 62, 255),
        "D": (166, 92, 38, 255),
        "L": (246, 222, 180, 255),
        "M": (150, 78, 30, 255),
        "N": (112, 58, 22, 255),
        "E": (124, 196, 128, 255),
        "p": (232, 150, 150, 255),
    },
    # Tortoiseshell is not a recoloured tabby: the ground is near-black and the
    # ginger arrives in irregular patches, so it needs its own marking map too.
    #
    # The dark ground is a warm grey-brown rather than the real animal's near
    # black. A true black cat is invisible against this game's black background
    # -- the silhouette simply vanishes, which no amount of outlining fixes.
    "tortoiseshell": {
        ".": (0, 0, 0, 0),
        "o": OUTLINE,
        "B": (86, 70, 72, 255),
        "D": (58, 47, 49, 255),
        "L": (226, 198, 150, 255),
        "M": (206, 118, 46, 255),
        "N": (150, 78, 30, 255),
        "E": (226, 170, 72, 255),
        "p": (196, 128, 128, 255),
    },
}

DEFAULT_COAT = "orange_tabby"
