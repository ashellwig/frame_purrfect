extends Node2D


@export var next_level: PackedScene


var level_time: float = 0.0
var start_level_msec: float = 0.0


#@onready var collision_polygon_2d: CollisionPolygon2D = (
		#$StaticBody2D/CollisionPolygon2D
#)
#@onready var polygon_2d: Polygon2D = (
		#$StaticBody2D/CollisionPolygon2D/Polygon2D
#)
@onready var level_completed: ColorRect = $CanvasLayer/LevelCompleted
@onready var start_in: ColorRect = %StartIn
@onready var start_in_label: Label = %StartInLabel
@onready var animation_player: AnimationPlayer = $AnimationPlayer
@onready var level_time_lable: Label = %LevelTimeLable


func _ready() -> void:
	RenderingServer.set_default_clear_color(Color.BLACK)

	#polygon_2d.polygon = collision_polygon_2d.polygon

	if not next_level is PackedScene:
		level_completed.next_level_button.text = "Complete"
		next_level = load("res://completion_screen.tscn")

	Events.level_completed.connect(show_level_completed)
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
	level_time_lable.text =  (str(level_time / 1000) + "s")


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
	LevelCompletionTimes.level_completion_times.append(float(level_time_lable.text))


## Reattempt the current level on selection of the "RetryButton".
func _on_level_completed_retry() -> void:
	retry()


## Go to next level on selection of the "NextLevelButton".
func _on_level_completed_next_level() -> void:
	go_to_next_level()
