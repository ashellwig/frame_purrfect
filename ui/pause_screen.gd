extends ColorRect
## Pause overlay, toggled with the `pause` action (Escape).
##
## This node runs with process_mode ALWAYS so it still receives input while the
## tree is paused -- `levels/world.gd` cannot do that itself, because its children
## inherit its process mode and the cat would carry on moving.


signal exit_to_menu()


@onready var resume_button: Button = %ResumeButton
@onready var menu_button: Button = %PauseMenuButton


func _unhandled_input(event: InputEvent) -> void:
	if not event.is_action_pressed("pause"):
		return

	if visible:
		get_viewport().set_input_as_handled()
		resume()
	elif not get_tree().paused:
		# An already-paused tree means the countdown or the level-completed
		# screen owns the pause, so stay out of its way.
		get_viewport().set_input_as_handled()
		_open()


func _open() -> void:
	show()
	get_tree().paused = true
	resume_button.grab_focus()


## Close the overlay and hand control back to the level.
func resume() -> void:
	hide()
	get_tree().paused = false


func _on_resume_button_pressed() -> void:
	resume()


func _on_pause_menu_button_pressed() -> void:
	exit_to_menu.emit()
