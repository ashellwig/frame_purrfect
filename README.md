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

## Contributing

I welcome any assistance in developing this game, particularly because this is
my first attempt at using Godot and I am by no means an artist.

### What We Need

We are really in need of artists for creating the scene assets and fixing
my horrible player sprite and improve its animation. See the [issues][1]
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
