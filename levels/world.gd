extends Node2D


enum Biome { FOREST, DOWNTOWN, ICE }

const BACKDROPS := [
	preload("res://art/biomes/forest/background.png"),
	preload("res://art/biomes/downtown/background.png"),
	preload("res://art/biomes/ice/background.png"),
]
const ICE_TRACTION := 0.35
const TERRAIN_TEXTURES := [
	[
		preload("res://art/biomes/forest/tileset.png"),
		preload("res://art/biomes/forest/slopes.png"),
		preload("res://art/biomes/forest/slopes_flipped.png"),
	],
	[
		preload("res://art/biomes/downtown/tileset.png"),
		preload("res://art/biomes/downtown/slopes.png"),
		preload("res://art/biomes/downtown/slopes_flipped.png"),
	],
	[
		preload("res://art/biomes/ice/tileset.png"),
		preload("res://art/biomes/ice/slopes.png"),
		preload("res://art/biomes/ice/slopes_flipped.png"),
	],
]


@export var next_level: PackedScene

## 1-based position in the run. Each level trims RunState back to
## `level_number - 1` splits on load, so replaying a level -- whether from the
## Retry button or from a checkpoint bounce -- never leaves a stale split
## behind.
@export var level_number: int = 1

## Where a death sends the player. Empty means respawn in place at the level's
## own start, which is the behaviour for the early levels. The late levels set
## this to level three, so failing there costs you the whole hard stretch.
##
## A path rather than a PackedScene on purpose: level three already points at
## level four through `next_level`, and an ext_resource pointing back would be
## a cycle Godot cannot resolve -- it drops one side and leaves a null.
@export_file("*.tscn") var death_restarts_at: String = ""


var level_time: float = 0.0
var start_level_msec: float = 0.0

var _collectibles: Array[Collectible] = []

@onready var level_completed: ColorRect = $CanvasLayer/LevelCompleted
@onready var pause_screen: ColorRect = $CanvasLayer/PauseScreen
@onready var start_in: ColorRect = %StartIn
@onready var start_in_label: Label = %StartInLabel
@onready var animation_player: AnimationPlayer = $AnimationPlayer
@onready var run_time_label: Label = %RunTimeLabel
@onready var fish_count_label: Label = %FishCountLabel
@onready var level_tile_map: TileMapLayer = $LevelTileMap
@onready var run_count_label: Label = %RunCountLabel


func _ready() -> void:
	_apply_biome()
	RunState.rewind_to(level_number - 1)
	Audio.play_music(Audio.LEVEL_MUSIC)
	_frame_camera()

	if not next_level is PackedScene:
		level_completed.next_level_button.text = "Complete"
		next_level = load("res://ui/completion_screen.tscn")

	# Collected pickups are hidden rather than freed, so this list stays valid
	# for the whole level and can be handed back on death.
	for node in get_tree().get_nodes_in_group(Collectible.GROUP):
		_collectibles.append(node as Collectible)

	Events.level_completed.connect(show_level_completed)
	Events.collectible_collected.connect(_on_collectible_collected)
	Events.player_died.connect(_on_player_died)

	# Fixed for the whole level: the attempt number only moves on Start Game.
	# `maxi` so a level opened straight from the editor, with no Start Game
	# behind it, reads "RUN 1" rather than "RUN 0".
	run_count_label.text = "RUN %d" % [maxi(RunState.run_number, 1)]
	_update_counters()

	get_tree().paused = true
	start_in.visible = true

	await LevelTransition.fade_from_black()
	animation_player.play("countdown")
	await animation_player.animation_finished

	get_tree().paused = false
	start_in.visible = false

	start_level_msec = Time.get_ticks_msec()


func _apply_biome() -> void:
	var biome := Biome.FOREST
	match level_number:
		4: biome = Biome.DOWNTOWN
		5: biome = Biome.ICE
	$Backdrop/Sky.texture = BACKDROPS[biome]

	# Copy the authored atlas sources before swapping their textures. Source IDs,
	# tile coordinates, and collision polygons stay shared across biome designs.
	var tiles := level_tile_map.tile_set.duplicate() as TileSet
	for source_id in TERRAIN_TEXTURES[biome].size():
		var source := tiles.get_source(source_id).duplicate() as TileSetAtlasSource
		source.texture = TERRAIN_TEXTURES[biome][source_id]
		tiles.remove_source(source_id)
		tiles.add_source(source, source_id)
	level_tile_map.tile_set = tiles

	if biome == Biome.ICE:
		$Cat.ground_traction = ICE_TRACTION


## Keep the clock honest.
##
## `level_time` is this level's own split, which is what `finish_level()`
## records. `RunState.run_seconds` is the run's real length and is what the HUD
## shows: it is advanced here and cleared only by Start Game, so it keeps
## climbing through a death, through a Retry, and through a checkpoint bounce
## back to level three. Two earlier versions were wrong in different ways --
## first a per-level clock that reset at every level boundary, then the sum of
## the banked splits, which fell *backwards* when a bounce discarded three of
## them.
##
## `_process` stops while the tree is paused -- the countdown, the pause menu,
## the level-complete screen -- so none of those time against you.
func _process(delta: float) -> void:
	RunState.run_seconds += delta
	level_time = Time.get_ticks_msec() - start_level_msec
	run_time_label.text = RunState.format_time(RunState.run_seconds)


## How many pickups in this level have been collected.
func collected_count() -> int:
	var count: int = 0
	for item: Collectible in _collectibles:
		if item.collected:
			count += 1
	return count


## Refresh the pickup counter. The RUN line is not touched here: it is the
## attempt number, set once in `_ready()`, and it used to be a running total of
## pickups -- which meant it fell back down every time a death handed them in.
func _update_counters() -> void:
	var collected: int = collected_count()
	fish_count_label.text = "%s %d/%d" % [
			_pickup_noun(), collected, _collectibles.size()]


## What to call this level's pickups in the HUD. Levels two and four collect
## hearts, and a counter reading "FISH 2/3" over a row of hearts looks like a
## bug in the level.
func _pickup_noun() -> String:
	var nouns := {}
	for item: Collectible in _collectibles:
		nouns[item.hud_name] = true
	if nouns.size() == 1:
		return str(nouns.keys()[0])
	return "PICKUPS"


func _on_collectible_collected() -> void:
	_update_counters()

	if collected_count() == _collectibles.size():
		Events.level_completed.emit.call_deferred()


## Hand every pickup back, so a death really does restart the level. Without
## this you could gather all but one fish, die, and then finish by grabbing a
## single fish from the spawn point.
##
## Levels that set `death_restarts_at` send the player to that level instead;
## the destination trims RunState itself via its own `level_number`.
func _on_player_died() -> void:
	if not death_restarts_at.is_empty():
		_restart_at_checkpoint.call_deferred()
		return

	for item: Collectible in _collectibles:
		item.restore()
	_update_counters()


func _restart_at_checkpoint() -> void:
	await LevelTransition.fade_to_black()
	get_tree().paused = false
	get_tree().change_scene_to_file(death_restarts_at)


## Reloads the current level.
func retry() -> void:
	await LevelTransition.fade_to_black()
	get_tree().paused = false
	get_tree().reload_current_scene()


## Progresses the game to the next level.
func go_to_next_level() -> void:
	if not next_level is PackedScene:
		return

	await LevelTransition.fade_to_black()
	get_tree().paused = false
	get_tree().change_scene_to_packed(next_level)


## Shows the level completed screen and pauses the game.
func show_level_completed() -> void:
	level_completed.show()
	level_completed.retry_button.grab_focus()

	get_tree().paused = true
	RunState.finish_level(level_time / 1000.0, _collectibles.size())


## Reattempt the current level on selection of the "RetryButton".
func _on_level_completed_retry() -> void:
	retry()


## Go to next level on selection of the "NextLevelButton".
func _on_level_completed_next_level() -> void:
	go_to_next_level()


## Leave the level for the main menu on the pause screen's "Main Menu" button.
func _on_pause_screen_exit_to_menu() -> void:
	pause_screen.resume()
	await LevelTransition.fade_to_black()
	get_tree().change_scene_to_file("res://ui/start_menu.tscn")


## Stop the camera showing the void outside the level.
##
## The cat carries the only Camera2D and it had no limits, which did not matter
## much at a 384x216 viewport but became obvious at 960x540: a spawn point near
## an edge put half the frame outside the map. Limits come from the tilemap's
## own used rect, so hand-built and generated levels both get them without
## anyone having to remember.
func _frame_camera() -> void:
	var camera := get_node_or_null("Cat/Camera2D") as Camera2D
	if camera == null or level_tile_map.tile_set == null:
		return
	var used := level_tile_map.get_used_rect()
	if used.size == Vector2i.ZERO:
		return
	var cell := level_tile_map.tile_set.tile_size
	camera.limit_left = used.position.x * cell.x
	camera.limit_top = used.position.y * cell.y
	camera.limit_right = used.end.x * cell.x
	camera.limit_bottom = used.end.y * cell.y
