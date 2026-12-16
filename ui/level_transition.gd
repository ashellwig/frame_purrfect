extends CanvasLayer


@onready var animation_player: AnimationPlayer = $AnimationPlayer


## Adds a black black rectangle over the whole screen and fades to transparent.
func fade_from_black() -> void:
	animation_player.play("fade_from_black")
	await animation_player.animation_finished


## Adds a transparent black rectangle over the whole screen and fades to black.
func fade_to_black() -> void:
	animation_player.play("fade_to_black")
	await animation_player.animation_finished
