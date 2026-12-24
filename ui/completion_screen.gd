extends Control
## End of a full playthrough: show the total, take a name, record the run.
##
## The name field kept focus through `editable = false`, through hiding the
## prompt, and through the whole wait for the server, so on a phone the system
## keyboard stayed up over the result line and the Leaderboard button with no
## way to dismiss it. `KeyboardDismiss` handles the tap-away case; this screen
## calls `close()` on it at the points where it knows the player has finished
## typing.


@onready var total_label: Label = %TotalLabel
@onready var splits_label: Label = %SplitsLabel
@onready var name_prompt: VBoxContainer = %NamePrompt
@onready var name_edit: LineEdit = %NameEdit
@onready var submit_button: Button = %SubmitButton
@onready var result_label: Label = %ResultLabel
@onready var leaderboard_button: Button = %LeaderboardButton
@onready var menu_button: Button = %MenuButton

var _keyboard: KeyboardDismiss


func _ready() -> void:
	Audio.play_music(Audio.MENU_MUSIC)
	LevelTransition.fade_from_black()

	var total: float = RunState.total_time()
	total_label.text = "Total  %s" % RunState.format_time(total)
	splits_label.text = _format_splits()

	name_edit.max_length = Leaderboard.MAX_NAME_LENGTH
	name_edit.text = RunState.player_name
	result_label.hide()

	_keyboard = KeyboardDismiss.watching([name_edit] as Array[Control])
	add_child(_keyboard)

	# Nothing to submit if the run never recorded a level (e.g. the scene was
	# opened directly), so skip straight to the buttons.
	if RunState.level_times.is_empty():
		name_prompt.hide()
		menu_button.grab_focus()
	elif KeyboardDismiss.in_use():
		# Focusing the field would open the system keyboard over the totals the
		# player just earned, before they have read them. Let them tap the field
		# when they are ready.
		submit_button.grab_focus()
	else:
		name_edit.grab_focus()


## The per-level splits, and what the deaths cost.
##
## The splits are the attempts that worked, so on any run with a death they add
## up to less than the total -- which looks like an arithmetic error unless the
## difference is named. It is the more interesting number anyway: it is how much
## of the run the spikes took.
func _format_splits() -> String:
	var parts: PackedStringArray = []
	for index in RunState.level_times.size():
		parts.append("L%d %s" % [
				index + 1, RunState.format_time(RunState.level_times[index])])

	var lost: float = RunState.total_time() - RunState.splits_total()
	# A hair of slack: the total is accumulated per frame and the splits from
	# the millisecond clock, so they never agree to the last decimal.
	if lost > 0.05:
		parts.append("+%s dying" % RunState.format_time(lost))

	return "  ".join(parts)


func _submit() -> void:
	var entered: String = Leaderboard.sanitize_name(name_edit.text)
	RunState.player_name = entered

	# Before the await, not after: the request can take seconds, and the keyboard
	# must not sit over "Saving..." for all of them.
	_keyboard.close()

	# Mashing Enter would otherwise post the run several times over.
	submit_button.disabled = true
	name_edit.editable = false
	result_label.text = "Saving..."
	result_label.show()

	var outcome: Dictionary = await Leaderboard.submit(
			entered,
			RunState.total_time(),
			RunState.level_times,
			RunState.total_collectibles()
	)

	name_prompt.hide()
	var local_rank: int = int(outcome["local_rank"])
	var global_rank: int = int(outcome["global_rank"])
	var problem: String = str(outcome["error"])

	# The run is on the local board either way, so the wording never suggests it
	# was lost -- only that it did not reach the global board.
	if global_rank > 0:
		result_label.text = "Saved as %s -- #%d global, #%d here" % [
				entered, global_rank, local_rank]
	elif problem.is_empty():
		result_label.text = "Saved as %s -- rank #%d" % [entered, local_rank]
	else:
		result_label.text = "Saved here as #%d. %s" % [local_rank, problem]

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
	# Leaving the scene does not close the keyboard on its own, and the next
	# screen has nothing to type into.
	_keyboard.close()
	await LevelTransition.fade_to_black()
	get_tree().change_scene_to_file("res://ui/leaderboard_screen.tscn")


## Return to main menu on pressing the "MenuButton".
func _on_menu_button_pressed() -> void:
	_keyboard.close()
	Leaderboard.last_rank = -1
	await LevelTransition.fade_to_black()
	get_tree().change_scene_to_file("res://ui/start_menu.tscn")
