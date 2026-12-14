extends Control
## Shows the local leaderboard, fastest full run first.


@onready var entry_grid: GridContainer = %EntryGrid
@onready var empty_label: Label = %EmptyLabel
@onready var back_button: Button = %BackButton


func _ready() -> void:
	LevelTransition.fade_from_black()
	_populate()
	back_button.grab_focus()


func _populate() -> void:
	for child in entry_grid.get_children():
		child.queue_free()

	var entries: Array[Dictionary] = Leaderboard.entries()
	empty_label.visible = entries.is_empty()
	entry_grid.visible = not entries.is_empty()
	if entries.is_empty():
		return

	_add_header()
	for index in entries.size():
		var entry: Dictionary = entries[index]
		# The run just submitted is highlighted so the player can find it.
		var highlight: bool = (index + 1) == Leaderboard.last_rank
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
		label.add_theme_font_size_override("font_size", 8)
		label.add_theme_color_override("font_color", Color(0.55, 0.55, 0.6))
		label.horizontal_alignment = (
				HORIZONTAL_ALIGNMENT_LEFT if text == "NAME"
				else HORIZONTAL_ALIGNMENT_RIGHT
		)
		entry_grid.add_child(label)


func _add_cell(text: String, highlight: bool, alignment: int) -> void:
	var label := Label.new()
	label.text = text
	label.add_theme_font_size_override("font_size", 8)
	label.horizontal_alignment = alignment
	if highlight:
		label.add_theme_color_override("font_color", Color(1, 0.82, 0.4))
	entry_grid.add_child(label)


## Return to the main menu on pressing the "BackButton".
func _on_back_button_pressed() -> void:
	Leaderboard.last_rank = -1
	await LevelTransition.fade_to_black()
	get_tree().change_scene_to_file("res://start_menu.tscn")
