# Frame Perfect

This is a fodian-style game designed to be frustrating after the first two
levels, where the player will need to try over and over again to know which
part of each platform is actually safe.

## Local Development

### Dependencies

1. `godot`: v4.8.stable.mono.official

### Build

Simply load the project in Godot and build the game. While there are plans to
move away from GDScript to C#, at the current time the game is fully written
in GDScript so no additional dependencies should be needed.

### Authoring Levels

Levels one and two were drawn by hand in the editor. Levels three onward are
generated from ASCII maps in [`tools/build_levels.py`](tools/build_levels.py),
which is quicker to iterate on than clicking tiles, and which checks each map
against the player's measured jump arc before writing the scene:

```bash
python3 -I tools/build_levels.py
```

Edit the maps at the top of that file and re-run it to regenerate
`level_three.tscn` through `level_five.tscn`. Autotiling, spike placement and
the `next_level` chain are all derived from the map, so the generated scenes
should not be edited by hand — changes there will be overwritten.

The script's `MOVEMENT NOTES` docstring records the player's jump envelope as
measured in-engine (how wide a pit is clearable, how far a two-tile climb can
reach), and every map is flood-filled against it before being written. A map
that builds without warnings is completable; one that is accidentally
impossible fails the build instead of shipping.

### Authoring the Character Sprite

The cat lives at `cat_sprite.png`: a 240x20 sheet of ten 24x20 frames
(2 idle, 6 run, 2 jump), drawn at the game's native resolution so it stays
crisp next to the 16 px tiles.

To edit it in [Pixelorama](https://orama-interactive.itch.io/pixelorama):

1. **File → Import → Spritesheet (new project)**, pick `cat_sprite.png`, and
   set it to **10 horizontal frames, 1 vertical**. Opening the PNG directly
   works too, but gives you one flat 240x20 image instead of ten frames.
2. Draw. The palette is four colours on purpose — white for the near side of
   the body, `#9696 9e` grey for the far legs, black for the eye and nose, and
   transparent. Keep the paws on the bottom row: `cat.tscn` positions the
   sprite 10 px above the body origin and assumes the feet sit at the frame's
   bottom edge.
3. **File → Export**, as a horizontal spritesheet, over `cat_sprite.png`.
   Godot reimports on focus; the frame regions in `cat.tscn` are fixed, so
   nothing else needs updating as long as the frame count and order hold.

Individual frames are also written to `art/cat_frames/` if you would rather
work on one pose at a time, alongside blown-up previews for checking the
silhouette.

`tools/draw_cat.py` regenerates the sheet from scratch. It is how the current
art was produced — the torso is hand-placed ASCII and the legs are generated
from a walk-cycle phase. **Running it overwrites `cat_sprite.png`**, so once
you start drawing in Pixelorama, stop running it.

The fish collectible works the same way: `fish.png` is a 16x16 sprite that
`tools/draw_fish.py` regenerates, with a preview at `art/fish_preview.png`.
Both scripts share `tools/pixelart.py` for the palette and raster helpers, so
the cat, the fish and the heart stay a matched set — white fill, black
outline, no anti-aliasing.

## Contributing

I welcome any assistance in developing this game, particularly because this is
my first attempt at using Godot and I am by no means an artist.

### What We Need

We are really in need of artists for creating the scene assets. The player
sprite has been redrawn at native resolution (see *Authoring the Character
Sprite* above) but there is plenty of room to improve it. See the [issues][1]
page to see what is currently lacking.

If you are a *developer* working on the actual codebase, make sure you
**fully** adhear to the [GDScript Style Guide][6] prior to our move to C#. Once
we move to C#, an additional style guide will be provided.

## Special Thanks

The first two levels were done following [Heartbeast's][4] amazing
[tutorial series][5] for me to learn how to use
GoDot. Check it out! He is also on GitHub at [uheartbeast][2] and you can
find his original repository for the tutorial at
[uheartbeast/Heart-Platformer-Godot-4][3].

The levels that occur after the first two are designed to be incredibly
difficult and far less forgiving than [Heartbeast]'s really kind mechanics.

[1]: https://github.com/ashellwig/frame_perfect/issues
[2]: https://github.com/uheartbeast
[3]: https://github.com/uheartbeast/Heart-Platformer-Godot-4
[4]: https://www.youtube.com/@uheartbeast
[5]: https://www.youtube.com/playlist?list=PL9FzW-m48fn0i9GYBoTY-SI3yOBZjH1kJ
[6]: https://docs.godotengine.org/en/stable/tutorials/scripting/gdscript/gdscript_styleguide.html
