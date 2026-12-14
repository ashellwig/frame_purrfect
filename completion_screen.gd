extends Control
## End of a full playthrough: show the total, take a name, record the run.


@onready var total_label: Label = %TotalLabel
@onready var splits_label: Label = %SplitsLabel
@onready var name_prompt: VBoxContainer = %NamePrompt
@onready var name_edit: LineEdit = %NameEdit
@onready var submit_button: Button = %SubmitButton
@onready var result_label: Label = %ResultLabel
@onready var leaderboard_button: Button = %LeaderboardButton
@onready var menu_button: Button = %MenuButton


func _ready() -> void:
	LevelTransition.fade_from_black()

	var total: float = RunState.total_time()
	total_label.text = "Total  %s" % RunState.format_time(total)
	splits_label.text = _format_splits()

	name_edit.max_length = Leaderboard.MAX_NAME_LENGTH
	name_edit.text = RunState.player_name
	result_label.hide()

	# Nothing to submit if the run never recorded a level (e.g. the scene was
	# opened directly), so skip straight to the buttons.
	if RunState.level_times.is_empty():
		name_prompt.hide()
		menu_button.grab_focus()
	else:
		name_edit.grab_focus()


func _format_splits() -> String:
	var parts: PackedStringArray = []
	for index in RunState.level_times.size():
		parts.append("L%d %s" % [
				index + 1, RunState.format_time(RunState.level_times[index])])
	return "  ".join(parts)


func _submit() -> void:
	var entered: String = Leaderboard.sanitize_name(name_edit.text)
	RunState.player_name = entered

	var rank: int = Leaderboard.submit(
			entered,
			RunState.total_time(),
			RunState.level_times,
			RunState.total_collectibles()
	)

	name_prompt.hide()
	result_label.text = "Saved as %s - rank #%d" % [entered, rank]
	result_label.show()
	leaderboard_button.grab_focus()


## Record the run on pressing the "SubmitButton".
func _on_submit_button_pressed() -> void:
	_submit()


## Pressing Enter in the name field submits too.
func _on_name_edit_text_submitted(_text: String) -> void:
	_submit()


## Show the leaderboard on pressing the "LeaderboardButton".
func _on_leaderboard_button_pressed() -> void:
	await LevelTransition.fade_to_black()
	get_tree().change_scene_to_file("res://leaderboard_screen.tscn")


## Return to main menu on pressing the "MenuButton".
func _on_menu_button_pressed() -> void:
	Leaderboard.last_rank = -1
	await LevelTransition.fade_to_black()
	get_tree().change_scene_to_file("res://start_menu.tscn")
