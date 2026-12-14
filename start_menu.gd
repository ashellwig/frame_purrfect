extends CenterContainer


@onready var start_game_button: Button = %StartGameButton


func _ready() -> void:
	# Reached from the leaderboard or completion screen via fade_to_black, which
	# leaves the overlay opaque; without this the menu sits behind black.
	LevelTransition.fade_from_black()
	start_game_button.grab_focus()


## Handle interaction with the start menu's "Start Game" button
## and begins the game at Level One.
func _on_start_game_button_pressed() -> void:
	# A fresh run: drop the previous playthrough's times and fish counts.
	RunState.begin_run()
	await LevelTransition.fade_to_black()
	get_tree().change_scene_to_file("res://level_one.tscn")


## Show the leaderboard on pressing the "LeaderboardButton".
func _on_leaderboard_button_pressed() -> void:
	await LevelTransition.fade_to_black()
	get_tree().change_scene_to_file("res://leaderboard_screen.tscn")


## Handle interaction with the start menu's "Quit" button and exits the game.
func _on_quit_button_pressed() -> void:
	get_tree().quit()
