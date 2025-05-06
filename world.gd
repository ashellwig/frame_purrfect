extends Node2D


#@onready var collision_polygon_2d: CollisionPolygon2D = (
		#$StaticBody2D/CollisionPolygon2D
#)
#@onready var polygon_2d: Polygon2D = (
		#$StaticBody2D/CollisionPolygon2D/Polygon2D
#)


@export var next_level: PackedScene


@onready var level_completed: ColorRect = $CanvasLayer/LevelCompleted


func _ready() -> void:
	RenderingServer.set_default_clear_color(Color.BLACK)
	#polygon_2d.polygon = collision_polygon_2d.polygon
	Events.level_completed.connect(show_level_completed)


## Shows the level completed screen and pauses the game.
func show_level_completed() -> void:
	level_completed.show()

	get_tree().paused = true

	if not next_level is PackedScene:
		return

	await LevelTransition.fade_to_black()
	get_tree().paused = false
	get_tree().change_scene_to_packed(next_level)
	LevelTransition.fade_from_black()
