extends Node2D


@export var next_level: PackedScene


var level_time: float = 0.0
var start_level_msec: float = 0.0

var _collectibles: Array[Collectible] = []

@onready var level_completed: ColorRect = $CanvasLayer/LevelCompleted
@onready var start_in: ColorRect = %StartIn
@onready var start_in_label: Label = %StartInLabel
@onready var animation_player: AnimationPlayer = $AnimationPlayer
@onready var level_time_lable: Label = %LevelTimeLable
@onready var fish_count_label: Label = %FishCountLabel
@onready var run_count_label: Label = %RunCountLabel


func _ready() -> void:
	if not next_level is PackedScene:
		level_completed.next_level_button.text = "Complete"
		next_level = load("res://completion_screen.tscn")

	# Collected pickups are hidden rather than freed, so this list stays valid
	# for the whole level and can be handed back on death.
	for node in get_tree().get_nodes_in_group(Collectible.GROUP):
		_collectibles.append(node as Collectible)

	Events.level_completed.connect(show_level_completed)
	Events.collectible_collected.connect(_on_collectible_collected)
	Events.player_died.connect(_on_player_died)

	_update_counters()

	get_tree().paused = true
	start_in.visible = true

	await LevelTransition.fade_from_black()
	animation_player.play("countdown")
	await animation_player.animation_finished

	get_tree().paused = false
	start_in.visible = false

	start_level_msec = Time.get_ticks_msec()


func _process(_delta: float) -> void:
	level_time = Time.get_ticks_msec() - start_level_msec
	level_time_lable.text = RunState.format_time(level_time / 1000.0)


## How many pickups in this level have been collected.
func collected_count() -> int:
	var count: int = 0
	for item: Collectible in _collectibles:
		if item.collected:
			count += 1
	return count


func _update_counters() -> void:
	var collected: int = collected_count()
	fish_count_label.text = "FISH %d/%d" % [collected, _collectibles.size()]
	run_count_label.text = "RUN %d" % [RunState.total_collectibles() + collected]


func _on_collectible_collected() -> void:
	_update_counters()

	if collected_count() == _collectibles.size():
		Events.level_completed.emit.call_deferred()


## Hand every pickup back, so a death really does restart the level. Without
## this you could gather all but one fish, die, and then finish by grabbing a
## single fish from the spawn point.
func _on_player_died() -> void:
	for item: Collectible in _collectibles:
		item.restore()
	_update_counters()


## Reloads the current level.
func retry() -> void:
	# This level was already recorded when it completed; drop that split so
	# the replay does not add a second one for the same level.
	RunState.discard_last_level()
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
