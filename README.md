# Frame Purrfect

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

### Controls and Flow

Escape pauses, with Resume and Main Menu. The pause overlay runs with
`process_mode = ALWAYS` so it still receives input while the tree is paused --
`world.gd` cannot own that itself, because its children inherit its process mode
and the cat would keep moving. It refuses to open when the tree is *already*
paused, which is how it stays out of the way of the countdown and the
level-completed screen without needing to know about either.

Level three is a checkpoint. Levels one to three respawn you in place on death;
levels four and five set `death_restarts_at` and send you back to level three,
so failing late costs the whole hard stretch. Each level also calls
`RunState.rewind_to(level_number - 1)` as it loads, which makes the run
self-correcting -- replaying a level, whether via Retry or a checkpoint bounce,
never leaves a stale split behind.

`death_restarts_at` is a scene *path*, not a `PackedScene`. Level three already
points at level four through `next_level`, so an `ext_resource` pointing back
would be a cycle Godot cannot resolve: it drops one side and silently leaves a
null behind.

### Runs and the Leaderboard

A *run* is one playthrough of every level. `RunState` (autoload) holds the
per-level times and fish counts and is reset by **Start Game**; the completion
screen reads it, asks for a name, and hands the result to `Leaderboard`
(autoload), which ranks by total time.

Entries are stored as JSON at `user://leaderboard.json` — per-machine, with no
account behind it. **When sign-in via Google/Apple/Facebook lands, that is the
seam to replace:** keep `Leaderboard.entries()` and `Leaderboard.submit()` and
swap the file for a request. A `SCHEMA_VERSION` is written alongside the
entries so a migration can tell old local files apart, and the loader tolerates
a truncated or hand-edited file rather than taking the game down.

Pickups are **not** freed when collected — `collectible.gd` hides them and
disables monitoring, and `world.gd` hands them all back when the player dies.
Dying sends you to the start of the level, so without that you could gather
three of four fish, die, and finish the level by grabbing one fish from the
spawn point. `world.gd` owns the counting and the win condition; the pickups
only report that they were touched.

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

[1]: https://github.com/ashellwig/frame_purrfect/issues
[2]: https://github.com/uheartbeast
[3]: https://github.com/uheartbeast/Heart-Platformer-Godot-4
[4]: https://www.youtube.com/@uheartbeast
[5]: https://www.youtube.com/playlist?list=PL9FzW-m48fn0i9GYBoTY-SI3yOBZjH1kJ
[6]: https://docs.godotengine.org/en/stable/tutorials/scripting/gdscript/gdscript_styleguide.html
