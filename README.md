# Frame Purrfect

This is a fodian-style game designed to be frustrating after the first two
levels, where the player will need to try over and over again to know which
part of each platform is actually safe.

[Privacy policy](PRIVACY.md) · [Licence](LICENSE) · [Releasing](RELEASING.md)

## Project Layout

Organised by feature, following Godot's
[project organization](https://docs.godotengine.org/en/stable/tutorials/best_practices/project_organization.html)
guidance: a scene, its script and its art live together, so deleting or reusing
a feature is one folder. File names are `snake_case`.

| Folder | What lives there |
| --- | --- |
| `actors/cat/` | The player: scene, script, the three movement-tuning resources and both coat sprite sheets |
| `collectibles/` | Fish and heart pickups, with their sprites and the shared `collectible.gd` |
| `hazards/` | Spikes and the hazard area |
| `levels/` | `world.gd`/`world.tscn` (the level base scene), all five levels, the tile map and its tile sheets |
| `ui/` | One `.gd`/`.tscn` pair per screen; `ui/theme/` holds the themes and the font |
| `ui/touch/` | On-screen touch buttons for iOS/Android, and the icons they draw |
| `core/` | Autoloads with no network ties: `Events`, `Audio`, `RunState`, `Settings` |
| `audio/` | Generated music and sound effects, and the Music/SFX bus layout |
| `backend/` | Everything that talks to Supabase: `Supabase`, `SupabaseConfig`, the Google loopback listener and the leaderboard |
| `tests/` | Headless checks and screenshot tools (excluded from exports) |
| `tools/` | Python generators for levels, art and the icon (not part of the game) |
| `art/` | Source and reference art (excluded from exports) |
| `supabase/` | Database migrations, email templates and production notes |
| `itch/` | itch.io page copy and screenshots |
| `ios/` | Generated iOS app icon set and launch screen image, read by the export preset |
| `addons/` | Third-party plugins, kept apart as the guide recommends |

`icon.png` stays at the root because Godot expects the project icon there.

## Local Development

### Dependencies

1. `godot`: v4.8.stable.mono.official

### Build

Simply load the project in Godot and build the game. While there are plans to
move away from GDScript to C#, at the current time the game is fully written
in GDScript so no additional dependencies should be needed.

### Exporting

[`.github/workflows/build.yml`](.github/workflows/build.yml) exports Windows,
macOS and Linux on every push to `main` and on every pull request, and attaches
the three binaries to the run as artifacts. The presets live in
[`export_presets.cfg`](export_presets.cfg), which is committed deliberately —
CI reads them by name, so renaming a preset means renaming it in the workflow.

CI uses **standard** Godot, not the `.mono` build the editor dependency above
names. Nothing in the project compiles C# — the `[dotnet]` block in
`project.godot` is a leftover assembly name — so the .NET runtime would be tens
of megabytes of nothing in every download. To export by hand you need the
matching standard editor and its export templates, since the `.mono` editor
looks for templates under `4.8.stable.mono` and will not find the plain ones:

```bash
godot --headless --import && godot --headless --export-release "Linux"
```

Windows and macOS both cross-compile from Linux. Two things to know: the `.exe`
keeps Godot's default icon, because writing one in needs `rcedit` and that would
drag wine into CI; and the macOS `.app` is ad-hoc signed only, which is enough
for Apple Silicon to run it but not enough to get past Gatekeeper without a
right-click → Open.

`rendering/textures/vram_compression/import_s3tc_bptc` is set to `true` in
`project.godot` on purpose — do not let it fall back to the default. A macOS
export targeting universal or x86_64 refuses outright when it is off ("Cannot
export for universal or x86_64 if S3TC BPTC texture format is disabled"), and
the default differs between hosts, so it worked from a Mac and failed on the
Linux CI runner. The art is lossless 2D with no VRAM compression, so it costs
nothing. The reason lives here rather than in `project.godot` because the editor
strips comments from that file every time it saves it.

### Tests

Every suite is a scene, not a `--script` run: `--script` does not register
autoload identifiers, so anything naming `Supabase` or `Leaderboard` will not
even parse there.

```bash
godot --headless res://tests/compile_all.tscn   # every script and scene loads
godot --headless res://tests/level_framing.tscn # every room covers the screen
godot --headless res://tests/biomes.tscn       # biome textures, collisions and ice traction
godot --headless res://tests/collectible_count.tscn # pickups match what the server expects
godot --headless res://tests/audio_check.tscn   # buses, loops, what plays when
godot --headless res://tests/touch_controls_check.tscn  # on-screen button wiring
godot --headless res://tests/keyboard_dismiss_check.tscn # text fields let go of focus
godot --headless res://tests/run_state_check.tscn # the run clock and the attempt counter
godot --headless res://tests/time_floors.tscn   # leaderboard floors cannot reject a real run
godot --headless res://tests/delete_account_check.tscn # the Delete Account control arms safely
godot --headless res://tests/e2e_oauth.tscn     # loopback listener and PKCE
godot --headless res://tests/e2e_supabase.tscn  # auth, RLS, run submission
godot --headless res://tests/e2e_flow.tscn      # menus and the board
godot --headless res://tests/e2e_verify.tscn    # email codes, via Mailpit
godot --headless res://tests/e2e_profile.tscn   # bio, coat, change of address
./supabase/tests/run.sh                         # the SQL, in a throwaway Postgres
```

Run `compile_all` first. It is the only one that loads *every* script, including
screens the main scene never reaches, and a scene whose script fails to parse
does not fail loudly — it hangs until the timeout with no output at all.

All but `compile_all` and `e2e_oauth`'s PKCE assertions need the local stack up
(`supabase start`).

### Authoring Levels

Levels one and two were drawn by hand in the editor. Levels three onward are
generated from ASCII maps in [`tools/build_levels.py`](tools/build_levels.py),
which is quicker to iterate on than clicking tiles, and which checks each map
against the player's measured jump arc before writing the scene:

```bash
python3 -I tools/build_levels.py
```

Edit the maps at the top of that file and re-run it to regenerate
`levels/level_three.tscn` through `levels/level_five.tscn`. Autotiling, spike placement and
the `next_level` chain are all derived from the map, so the generated scenes
should not be edited by hand — changes there will be overwritten.

**Every level must be at least 30 × 17 tiles.** The viewport is 960×540 and
tiles are 32 px, so 30.00 × 16.88 tiles are on screen at once. `levels/world.gd` clamps
the camera to the tilemap's used rect, and a room smaller than the screen on
either axis shows black outside its own walls. The generator refuses a map under
that size, and `tests/level_framing.tscn` checks all five scenes, hand-drawn ones
included. Grow a room by adding sky rows or empty columns, never by moving
existing geometry — every jump is tuned individually.

Levels one and two only exist as a tile byte array, so
[`tools/frame_hand_levels.py`](tools/frame_hand_levels.py) grows them without
touching any existing tile. Keep terrain on the inherited `LevelTileMap` node:
`levels/world.gd` reads that one by name, and terrain on any other layer leaves the
camera with no limits.

Levels 1–3 use the grassy forest biome, level 4 uses downtown, and level 5 uses
ice. `levels/world.gd` applies each biome's background and atlas textures when
the level loads. The atlases share the same tile coordinates and collision
shapes. Level 5 reduces ground traction for braking and reversals. Regenerate
the backdrops and atlases with `python3 -I tools/draw_biomes.py`.

The script's `MOVEMENT NOTES` docstring records the player's jump envelope as
measured in-engine (how wide a pit is clearable, how far a two-tile climb can
reach), and every map is flood-filled against it before being written. A map
that builds without warnings is completable; one that is accidentally
impossible fails the build instead of shipping.

### Authoring the Character Sprite

There is one sheet per coat — `actors/cat/cat_sprite_orange_tabby.png` and
`actors/cat/cat_sprite_tortoiseshell.png` — each 480x40: ten 48x40 frames (2 idle, 6 run,
2 jump), at the game's 2× art scale so it sits crisply beside the 32 px tiles.
The app icon is the tabby's first idle frame, built by `tools/make_icon.py` at
1024x1024 -- Apple's own recommended master size for both iOS and macOS, so
one file covers the Godot project icon, the macOS build and the iOS master
alike. `tools/make_ios_assets.py` derives every other size iOS asks for from
that master, plus the launch screen image, into `ios/` (which carries its own
`.gdignore`: the export preset reads these by path at export time, they are
never resources the running game loads, and packing them into the .pck would
grow every export, including the desktop ones nobody installs on a phone).
Re-run both after changing the cat's idle frame; see the generators' own
docstrings for why the iOS assets are flat and fully opaque -- no rounded
corners, no alpha -- where the project icon is not: iOS applies its own
corner mask and the App Store can refuse a 1024 icon that still has one.

To edit one in [Pixelorama](https://orama-interactive.itch.io/pixelorama):

1. **File → Import → Spritesheet (new project)**, pick the sheet, and set it to
   **10 horizontal frames, 1 vertical**. Opening the PNG directly works too,
   but gives you one flat 480x40 image instead of ten frames.
2. Draw. Keep the paws on the bottom row: `actors/cat/cat.tscn` places the sprite above
   the body origin and assumes planted feet sit at the frame's bottom edge.
   The generator reads each coat's base palette from `tools/coats.py`.
3. **File → Export**, as a horizontal spritesheet, over the same file. Godot
   reimports on focus; the frame regions in `actors/cat/cat.tscn` are fixed, so nothing
   else needs updating as long as the frame count and order hold.

Individual frames and previews are in `art/cat_frames/`.

Run `python3 -I tools/draw_cat.py` to regenerate both 480x40 sheets, individual
frames, and previews from the poses and coat details in the generator.

The fish collectible works the same way: `collectibles/fish.png` is now 32x32, and
`tools/draw_fish.py` is the generator, with a preview at `art/fish_preview.png`
(check its output size before overwriting, for the same reason).
Both scripts share `tools/pixelart.py` for the palette and raster helpers, so
the cat, the fish and the heart stay a matched set — white fill, black
outline, no anti-aliasing.

### Authoring Audio

Every sound and both music loops are synthesised by
[`tools/make_audio.py`](tools/make_audio.py) — no samples or recordings, so
there is no third-party licence to track. Re-run it rather than editing the
WAVs; it is seeded, so the output is byte-identical between runs.

```bash
python3 -I tools/make_audio.py
```

| Sound | When |
| --- | --- |
| `meow` | the cat dies (deliberately the loudest thing in the game) |
| `cronch` | a fish is eaten |
| `heart` | a heart is picked up |
| `jump` | every jump — short and quiet, with a little pitch variation |
| `level_complete` | the last pickup in a level |
| `click` | any button, wired automatically by `Audio` |

`menu.wav` plays on every full-screen menu and `level.wav` in every level; both
loop, and moving between two screens that share a track does not restart it.
The loop point is a `smpl` chunk inside the WAV, which Godot's importer reads by
default, so no import settings need touching. A pickup's sound is an exported
`pickup_sound` on the scene (`fish.tscn`, `heart.tscn`), so a new collectible
just picks one. Levels are balanced on the `Music` and `SFX` buses in
`audio/default_bus_layout.tres`, which the editor's Audio panel edits.

`audio/general/ios/session_category` is **3 (Playback)**, not the default
0 (Ambient). Ambient is iOS's "background sound" category and is muted by the
ring/silent switch, so the whole game was silent on a phone with the switch
flipped — which looks exactly like a build that shipped without its audio.
Playback is the category for audio that *is* the point of the app, and it
sounds with the switch either way. `mix_with_others` stays `false`, so the game
takes the output rather than playing over whatever music is already going.
(`project.godot` cannot carry a comment saying this: the editor strips comments
from it on every save, which is why it is written down here.)

### Releasing

A release is a git tag: push `v0.1.0` and
[`release.yml`](.github/workflows/release.yml) builds Linux, Windows and macOS,
creates the GitHub release and pushes the same builds to itch.io. Exported builds
talk to the hosted Supabase project, so `TARGET` in `backend/supabase_config.gd` must be
`Target.AUTO` when you tag — the workflow refuses anything else. See
[`RELEASING.md`](RELEASING.md) for the one-time setup and the known rough edges
(unsigned builds, no Windows `.exe` icon).

### Controls and Flow

On a touchscreen -- an iOS/Android export, or a desktop with one attached --
`ui/touch/touch_controls.tscn` shows Left/Right/Jump/Pause buttons over every
level. Each `TouchScreenButton` carries its own `action` string, so Godot
drives `Input` directly; `player.gd` reads `Input.is_action_pressed()` and
`get_axis()` exactly as it does for the keyboard, and `pause_screen.gd` reacts
to the "pause" action exactly as it reacts to Escape -- neither needed to
change. `TouchScreenButton` is a `Node2D`, not a `Button`, so it is invisible
to `Audio`'s "every button clicks" wiring -- these are held, not tapped, and a
click on every frame-perfect jump would get old fast. The buttons hide
whenever the tree is paused, so one held into the countdown, the pause menu or
the level-complete screen cannot keep walking the cat once that screen is up;
PauseButton only has to get a player *into* the pause screen, since its
Resume/Main Menu buttons are plain `Control`s and already touchable regardless.
Regenerate the icons with `python3 -I tools/draw_touch_icons.py` if you change
them; see that script for why they are drawn flat (no anti-aliasing) rather
than supersampled like the app icon.

Button placement was chosen blind and then verified on a real iPhone (14
Pro/15-class, A16) over USB from Xcode: Left/Right/Jump sit comfortably inside
the home-indicator gesture zone at the current ~30 px bottom margin, and Pause
sits alone in the top-left corner, clear of the FISH/RUN counter in the top
right.

Mobile screens are rarely 16:9 like the game's own 960x540, and
`window/stretch/scale_mode` is `integer` for crisp pixels on desktop -- where
the window is always an exact multiple of the viewport -- but `fractional` on
mobile via the `.mobile` feature-tag override in `project.godot`, so a phone's
off-ratio screen is filled rather than leaving unscaled margin on top of the
letterboxing the aspect mismatch already costs. `stretch/aspect` stays at its
default ("keep") on both: it decides how the mismatch is handled, not which
scale is picked, and "expand" would show world past what each level's camera
clamp was sized for.

Any screen with a text field attaches a
[`KeyboardDismiss`](ui/keyboard_dismiss.gd). Godot opens the phone's keyboard
when a `LineEdit` or `TextEdit` takes focus and closes it when that focus goes
away, which on a desktop happens by itself — some other control takes the click.
On a phone it frequently does not: a tap on a label, a container, or the
background focuses nothing, so the field keeps focus and the keyboard stays up
over the bottom half of a 540 px-tall screen. It also survives `editable =
false` and hiding the field, which is how the leaderboard name prompt left the
keyboard covering its own result line. `KeyboardDismiss` watches for a press
outside the field and closes it; screens additionally call `close()` where they
know typing is finished (on submit, and before leaving the scene). It uses
`_input` rather than `_gui_input` because the containers in between have
`mouse_filter = STOP` and swallow the press before any handler on the root sees
it.

Escape pauses, with Resume and Main Menu. The pause overlay runs with
`process_mode = ALWAYS` so it still receives input while the tree is paused --
`levels/world.gd` cannot own that itself, because its children inherit its process mode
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
per-level times and pickup counts and is reset by **Start Game**; the completion
screen reads it, asks for a name, and hands the result to `Leaderboard`
(autoload), which ranks by total time.

The HUD shows three numbers and each one means a different thing, which is
worth stating because two of them used to mean something else:

| HUD | Means | Changes when |
| --- | --- | --- |
| clock | **the whole run**, deaths and retries included | every frame the tree is not paused |
| `FISH 2/3` / `HEARTS 2/3` | pickups in **this level** | a pickup is taken, or a death hands them back |
| `RUN n` | the **attempt number** | **Start Game**, and nothing else |

`RUN n` is not a score and has nothing to do with pickups. Dying does not
advance it — a death is part of the attempt, and in a game built to kill you a
counter that moved on every death would say nothing. It lives in
`Settings.attempts` and is stored in `user://settings.json`, so it survives
quitting: "RUN 47" is the story, and a counter that went back to 1 every launch
would not be one. It was previously a running total of pickups, which meant it
fell *back down* whenever a death returned a level's pickups.

The clock has been wrong twice. First it was the current level's split alone, so
it reset to zero at every level boundary. Then it was the sum of the banked
splits, which *fell backwards* when a checkpoint bounce from level five
discarded three of them. It is now `RunState.run_seconds`, accumulated in
`levels/world.gd::_process()` and cleared by `begin_run()` and nothing else — so
it keeps climbing through a death, a Retry and a checkpoint bounce, and stops
only when you start again. Time the tree spends paused is still free.

**The splits therefore sum to less than the total**, by whatever the deaths
cost, and the completion screen names the difference (`+1:04 dying`) rather than
leaving it looking like an arithmetic error. `submit_run()` knows: its
total-versus-splits check is one-sided, because the total contains the splits
and so can only be larger.
[`tests/run_state_check.gd`](tests/run_state_check.gd) pins all of this down.

**Music can be muted** from the pause screen or the profile screen. The switch
reads "Music" and is ON when it plays, so it matches its own label;
`Settings.music_muted` is the inverse and is stored in `user://settings.json`.
It mutes the **Music bus** rather than stopping the player, so the track keeps
its position and unmuting drops back into it. Sound effects are untouched on
purpose — the meow is how you learn you died.

**The pickup total is written down twice and nothing links the copies.** A
level cannot be finished without every pickup in it, so a complete run always
reports the same number — which is why `submit_run()` on the server rejects any
other value as a forged payload. The server cannot see the scenes, so the number
lives in `run_collectible_total()` in
[`0003_collectible_total.sql`](supabase/migrations/0003_collectible_total.sql)
as well as in `RunState.RUN_COLLECTIBLES`. It was 11 when the levels were first
drawn; widening them to fill the 960x540 viewport took it to 18, the SQL was not
updated, and from then on every finished run was refused with *"a complete run
collects 11 fish, got 18"* and saved locally only. Change a level's pickups and
you must change the constant, the SQL function, **and redeploy the function**.
[`tests/collectible_count.gd`](tests/collectible_count.gd) counts what the
levels actually hold and fails if the constant drifts; keeping the SQL in step
with the constant is still on you.

Entries are stored as JSON at `user://leaderboard.json` — per-machine, with no
account behind it. **When sign-in via Google/Apple/Facebook lands, that is the
seam to replace:** keep `Leaderboard.entries()` and `Leaderboard.submit()` and
swap the file for a request. A `SCHEMA_VERSION` is written alongside the
entries so a migration can tell old local files apart, and the loader tolerates
a truncated or hand-edited file rather than taking the game down.

Pickups are **not** freed when collected — `collectibles/collectible.gd` hides them and
disables monitoring, and `levels/world.gd` hands them all back when the player dies.
Dying sends you to the start of the level, so without that you could gather
three of four fish, die, and finish the level by grabbing one fish from the
spawn point. `levels/world.gd` owns the counting and the win condition; the pickups
only report that they were touched.

## Special Thanks

The first two levels were done following [Heartbeast's][3] amazing
[tutorial series][4] for me to learn how to use
GoDot. Check it out! He is also on GitHub at [uheartbeast][1] and you can
find his original repository for the tutorial at
[uheartbeast/Heart-Platformer-Godot-4][2].

The levels that occur after the first two are designed to be incredibly
difficult and far less forgiving than [Heartbeast]'s really kind mechanics.

[1]: https://github.com/uheartbeast
[2]: https://github.com/uheartbeast/Heart-Platformer-Godot-4
[3]: https://www.youtube.com/@uheartbeast
[4]: https://www.youtube.com/playlist?list=PL9FzW-m48fn0i9GYBoTY-SI3yOBZjH1kJ
