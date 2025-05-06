extends CenterContainer


@onready var start_game_button: Button = %StartGameButton


func _ready() -> void:
	start_game_button.grab_focus()


## Handle interaction with the start menu's "Start Game" button
## and begins the game at Level One.
func _on_start_game_button_pressed() -> void:
	await LevelTransition.fade_to_black()
	get_tree().change_scene_to_file("res://level_one.tscn")
	LevelTransition.fade_from_black()


## Handle interaction with the start menu's "Quit" button and exits the game.
func _on_quit_button_pressed() -> void:
	get_tree().quit()
