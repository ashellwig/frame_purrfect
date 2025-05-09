extends Node2D


@export var next_level: PackedScene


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


func _ready() -> void:
	RenderingServer.set_default_clear_color(Color.BLACK)

	#polygon_2d.polygon = collision_polygon_2d.polygon

	Events.level_completed.connect(show_level_completed)
	get_tree().paused = true
	start_in.visible = true

	await LevelTransition.fade_from_black()
	animation_player.play("countdown")
	await animation_player.animation_finished

	get_tree().paused = false
	start_in.visible = false


## Shows the level completed screen and pauses the game.
func show_level_completed() -> void:
	level_completed.show()

	get_tree().paused = true

	await get_tree().create_timer(1.0).timeout

	if not next_level is PackedScene:
		return

	await LevelTransition.fade_to_black()
	get_tree().paused = false
	get_tree().change_scene_to_packed(next_level)
