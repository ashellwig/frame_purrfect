extends Control
## Shows a leaderboard, fastest full run first, for either board.
##
## Opens on whichever board the last run reached: if a run was just posted
## globally, that is the one worth looking at.

@onready var subtitle: Label = %Subtitle
@onready var global_button: Button = %GlobalButton
@onready var local_button: Button = %LocalButton
@onready var entry_grid: GridContainer = %EntryGrid
@onready var empty_label: Label = %EmptyLabel
@onready var back_button: Button = %BackButton

var _source: Leaderboard.Source = Leaderboard.Source.LOCAL


func _ready() -> void:
	Audio.play_music(Audio.MENU_MUSIC)
	LevelTransition.fade_from_black()
	# Land on the global board when the player is signed in, since that is the
	# one they cannot see any other way.
	_source = (Leaderboard.Source.GLOBAL if Supabase.is_signed_in()
			else Leaderboard.Source.LOCAL)
	back_button.grab_focus()
	await _show_source(_source)


func _show_source(source: Leaderboard.Source) -> void:
	_source = source
	global_button.set_pressed_no_signal(source == Leaderboard.Source.GLOBAL)
	local_button.set_pressed_no_signal(source == Leaderboard.Source.LOCAL)

	if source == Leaderboard.Source.LOCAL:
		subtitle.text = "Fastest runs on this machine"
		_populate(Leaderboard.entries(Leaderboard.Source.LOCAL), "No runs recorded yet.")
		return

	if not Supabase.is_signed_in():
		subtitle.text = "Global board"
		_populate([], "Sign in from the main menu to see the global board.")
		return

	# Only refetch when the cache is cold: flicking between tabs should not hit
	# the network every time.
	if not Leaderboard.global_loaded():
		subtitle.text = "Global board"
		_populate([], "Loading...")
		var error: String = await Leaderboard.refresh_global()
		# The player may have switched tabs or left while the request was out.
		if _source != Leaderboard.Source.GLOBAL or not is_inside_tree():
			return
		if not error.is_empty():
			_populate([], error)
			return

	subtitle.text = "Fastest runs worldwide"
	_populate(Leaderboard.entries(Leaderboard.Source.GLOBAL), "No runs posted yet.")


func _populate(entries: Array, empty_text: String) -> void:
	for child in entry_grid.get_children():
		child.queue_free()

	empty_label.text = empty_text
	empty_label.visible = entries.is_empty()
	entry_grid.visible = not entries.is_empty()
	if entries.is_empty():
		return

	var highlight_rank := (Leaderboard.last_global_rank
			if _source == Leaderboard.Source.GLOBAL else Leaderboard.last_rank)

	_add_header()
	for index in entries.size():
		var entry: Dictionary = entries[index]
		# The run just submitted is highlighted so the player can find it.
		var highlight: bool = (index + 1) == highlight_rank
		_add_cell("%d" % [index + 1], highlight, HORIZONTAL_ALIGNMENT_RIGHT)
		_add_cell(str(entry.get("name", "")), highlight, HORIZONTAL_ALIGNMENT_LEFT)
		_add_cell(
				RunState.format_time(float(entry.get("total_time", 0.0))),
				highlight,
				HORIZONTAL_ALIGNMENT_RIGHT
		)


func _add_header() -> void:
	for text: String in ["#", "NAME", "TIME"]:
		var label := Label.new()
		label.text = text
		label.add_theme_font_size_override("font_size", 16)
		label.add_theme_color_override("font_color", Color(0.55, 0.55, 0.6))
		label.horizontal_alignment = (
				HORIZONTAL_ALIGNMENT_LEFT if text == "NAME"
				else HORIZONTAL_ALIGNMENT_RIGHT
		)
		entry_grid.add_child(label)


func _add_cell(text: String, highlight: bool, alignment: int) -> void:
	var label := Label.new()
	label.text = text
	label.add_theme_font_size_override("font_size", 16)
	label.horizontal_alignment = alignment as HorizontalAlignment
	if highlight:
		label.add_theme_color_override("font_color", Color(1, 0.82, 0.4))
	entry_grid.add_child(label)


func _on_global_button_pressed() -> void:
	await _show_source(Leaderboard.Source.GLOBAL)


func _on_local_button_pressed() -> void:
	await _show_source(Leaderboard.Source.LOCAL)


## Return to the main menu on pressing the "BackButton".
func _on_back_button_pressed() -> void:
	Leaderboard.last_rank = -1
	Leaderboard.last_global_rank = -1
	await LevelTransition.fade_to_black()
	get_tree().change_scene_to_file("res://ui/start_menu.tscn")
