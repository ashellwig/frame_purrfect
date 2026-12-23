class_name KeyboardDismiss
extends Node
## Closes the phone's system keyboard when the player taps away from a field.
##
## Godot opens the system keyboard when a `LineEdit` or `TextEdit` takes focus
## and closes it when that focus goes away. On a desktop focus goes away by
## itself -- a click lands on some other control, which takes it. On a phone it
## often does not: a tap on a `Label`, on the background, or on a container
## focuses nothing, so the field keeps focus and the keyboard stays up, covering
## the bottom half of a 540px-tall game with no way to dismiss it.
##
## Attach one of these to a screen that has text fields:
##
##     _keyboard = KeyboardDismiss.watching([name_edit] as Array[Control])
##     add_child(_keyboard)
##
## and call `_keyboard.close()` wherever the screen itself knows the player is
## finished typing -- on submit, and before leaving the scene.
##
## `_input` rather than `_gui_input`: containers between a screen's root and its
## fields have `mouse_filter = STOP` by default and swallow the click, so a
## handler on the root never sees a tap on the empty space around a field.

var _fields: Array[Control] = []


## A node that watches `fields`, ready to be added as a child.
static func watching(fields: Array[Control]) -> KeyboardDismiss:
	var node := KeyboardDismiss.new()
	node.name = "KeyboardDismiss"
	node._fields = fields.duplicate()
	return node


## Whether typing on this device opens a keyboard over the game at all.
static func in_use() -> bool:
	return DisplayServer.has_feature(DisplayServer.FEATURE_VIRTUAL_KEYBOARD)


## Drop focus and close the keyboard.
##
## Both halves matter: `release_focus()` is what Godot's own keyboard handling
## keys off, and `virtual_keyboard_hide()` closes it even when focus has already
## moved elsewhere -- which is the case after a field is hidden or made
## read-only, neither of which reliably hands the keyboard back.
static func dismiss(field: Control) -> void:
	if field != null and field.has_focus():
		field.release_focus()
	DisplayServer.virtual_keyboard_hide()


## Close the keyboard, whichever watched field opened it.
##
## Safe to call when nothing is focused: the keyboard is told to close anyway,
## which covers a field that was hidden or made read-only while it still had
## focus -- exactly what the completion screen does on submit.
func close() -> void:
	dismiss(_focused_field())


func _ready() -> void:
	# The screens this sits on are not paused today, but a field on a paused
	# screen would still deserve a dismissable keyboard.
	process_mode = Node.PROCESS_MODE_ALWAYS


func _input(event: InputEvent) -> void:
	var field: Control = _focused_field()
	if field == null:
		return

	var pressed_at: Vector2 = _press_position(event)
	if pressed_at == Vector2.INF:
		return

	# Deliberately not consuming the event: a tap on a Save or Sign In button
	# has to still reach the button.
	if not field.get_global_rect().has_point(pressed_at):
		dismiss(field)


func _focused_field() -> Control:
	for field: Control in _fields:
		if is_instance_valid(field) and field.visible and field.has_focus():
			return field
	return null


## Where a press landed, or `Vector2.INF` for anything that is not a press.
func _press_position(event: InputEvent) -> Vector2:
	if event is InputEventScreenTouch and (event as InputEventScreenTouch).pressed:
		return (event as InputEventScreenTouch).position
	if event is InputEventMouseButton and (event as InputEventMouseButton).pressed:
		return (event as InputEventMouseButton).position
	return Vector2.INF
