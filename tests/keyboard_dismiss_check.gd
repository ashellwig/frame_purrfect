extends Node
## Check that tapping away from a text field gives up focus.
##
## Run with:
##   /Applications/Godot.app/Contents/MacOS/Godot --headless --path . tests/keyboard_dismiss_check.tscn
##
## Focus is the testable half of the phone keyboard problem. Whether iOS puts
## the keyboard away is the operating system's business and no headless run can
## see it -- but Godot only ever asks iOS to close the keyboard when the focused
## field loses focus, so "the field still has focus" is the bug, and that is
## checkable here.
##
## What this would have caught: the completion screen left `name_edit` focused
## through `editable = false`, through `name_prompt.hide()`, and through the
## whole wait for the server, so the keyboard sat over the result line it was
## meant to reveal.
##
## Needs no backend: signed out, `Leaderboard.submit()` returns "not signed in"
## without a request. It does leave one junk entry on the local board at
## `user://leaderboard.json`, the same way `e2e_flow` does.

const SCREENS := {
	"completion_screen": "res://ui/completion_screen.tscn",
	"auth_screen": "res://ui/auth_screen.tscn",
	"profile_screen": "res://ui/profile_screen.tscn",
}

var _passed: int = 0
var _failed: int = 0


func _ready() -> void:
	await _screens_attach_one()
	await _tap_away_drops_focus()
	await _close_drops_focus()
	await _submitting_drops_focus()

	print("%d passed, %d failed" % [_passed, _failed])
	print("RESULT %s" % ("PASS" if _failed == 0 else "FAIL"))
	get_tree().quit(1 if _failed > 0 else 0)


## Every screen with a text field has to carry a dismisser, or its keyboard has
## no way to close on a phone.
func _screens_attach_one() -> void:
	for label: String in SCREENS:
		var screen: Node = await _open(str(SCREENS[label]))
		var found: KeyboardDismiss = null
		for child: Node in screen.get_children():
			if child is KeyboardDismiss:
				found = child as KeyboardDismiss
		_check("%s attaches a KeyboardDismiss" % label, found != null, true)
		await _close_screen(screen)


func _tap_away_drops_focus() -> void:
	var screen: Node = await _open("res://ui/completion_screen.tscn")
	var field: LineEdit = screen.get_node("%NameEdit")

	field.grab_focus()
	_check("the name field can take focus", field.has_focus(), true)

	# A press inside the field must not dismiss: that is the player putting the
	# caret somewhere, not finishing.
	_press_at(field.get_global_rect().get_center())
	await get_tree().process_frame
	_check("a tap on the field keeps focus", field.has_focus(), true)

	# Somewhere the field is definitely not. A tap here used to focus nothing at
	# all, which is exactly why the keyboard stayed up.
	_press_at(field.get_global_rect().position - Vector2(0.0, 60.0))
	await get_tree().process_frame
	_check("a tap above the field drops focus", field.has_focus(), false)

	await _close_screen(screen)


func _close_drops_focus() -> void:
	var screen: Node = await _open("res://ui/auth_screen.tscn")
	var field: LineEdit = screen.get_node("%EmailEdit")
	field.grab_focus()
	_check("the email field can take focus", field.has_focus(), true)

	var dismisser: KeyboardDismiss = null
	for child: Node in screen.get_children():
		if child is KeyboardDismiss:
			dismisser = child as KeyboardDismiss
	if dismisser == null:
		_check("auth screen has a dismisser to call", false, true)
		await _close_screen(screen)
		return

	dismisser.close()
	_check("close() drops focus", field.has_focus(), false)
	await _close_screen(screen)


## The one that actually broke: submitting a run.
func _submitting_drops_focus() -> void:
	# A run with splits, so the screen shows the prompt rather than skipping it.
	RunState.begin_run()
	for i in 5:
		RunState.finish_level(20.0, 2)

	var screen: Node = await _open("res://ui/completion_screen.tscn")
	var field: LineEdit = screen.get_node("%NameEdit")
	_check("the prompt is shown for a real run",
			(screen.get_node("%NamePrompt") as Control).visible, true)

	field.grab_focus()
	field.text = "Mittens"
	_check("focused before submitting", field.has_focus(), true)

	# Not awaited: _submit() blocks on the network, and what matters is that it
	# lets go of the field BEFORE waiting, not after.
	@warning_ignore("return_value_discarded")
	screen._submit()
	_check("submitting drops focus before the request",
			field.has_focus(), false)

	RunState.begin_run()
	await _close_screen(screen)


func _press_at(position: Vector2) -> void:
	var touch := InputEventScreenTouch.new()
	touch.pressed = true
	touch.position = position
	get_tree().root.push_input(touch)


func _open(path: String) -> Node:
	var screen: Node = (load(path) as PackedScene).instantiate()
	add_child(screen)
	# Two frames: one for _ready, one for anything it deferred.
	await get_tree().process_frame
	await get_tree().process_frame
	return screen


func _close_screen(screen: Node) -> void:
	remove_child(screen)
	screen.queue_free()
	await get_tree().process_frame


func _check(label: String, got: Variant, want: Variant) -> void:
	if got == want:
		_passed += 1
		print("pass  %s -- %s" % [label, got])
		return
	_failed += 1
	print("FAIL  %s -- got %s, wanted %s" % [label, got, want])
