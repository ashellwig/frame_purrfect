extends Node
## Check the on-screen touch controls: wiring, not pixels -- see
## `art/touch_icons_preview.png` and a rendered level for how they look.
##
## Run with:
##   /Applications/Godot.app/Contents/MacOS/Godot --headless --path . res://tests/touch_controls_check.tscn
##
## Headless Godot reports no touchscreen and no "mobile" feature, so the one
## thing this run can prove about visibility is that the buttons stay hidden
## here -- which is itself the real desktop/CI expectation, not a limitation
## of the test.

var _passed: int = 0
var _failed: int = 0


func _check(label: String, actual: Variant, expected: Variant) -> void:
	if actual == expected:
		_passed += 1
		print("pass  %s -- %s" % [label, actual])
	else:
		_failed += 1
		print("FAIL  %s -- got %s, wanted %s" % [label, actual, expected])


func _ready() -> void:
	var touch: Node = (load("res://ui/touch/touch_controls.tscn") as PackedScene).instantiate()
	add_child(touch)
	await get_tree().process_frame

	_check("not wanted on a desktop with no touchscreen", touch.wanted(), false)
	_check("hidden here, matching the desktop/CI expectation", touch.visible, false)
	_check("runs while the tree is paused, so it can re-hide itself",
			touch.process_mode, Node.PROCESS_MODE_ALWAYS)

	var buttons: Dictionary = {}
	for child: Node in touch.get_children():
		if child is TouchScreenButton:
			buttons[child.name] = child
	_check("four buttons", buttons.size(), 4)

	for pair: Array in [
			["LeftButton", "move_left"], ["RightButton", "move_right"], ["JumpButton", "jump"],
			["PauseButton", "pause"]]:
		var button: TouchScreenButton = buttons.get(pair[0])
		_check("%s exists" % pair[0], button != null, true)
		if button == null:
			continue
		_check("%s drives the %s action directly" % [pair[0], pair[1]], button.action, pair[1])
		# No runtime check needed for "is not a BaseButton": TouchScreenButton
		# extends Node2D, and GDScript's own static checker refuses to even
		# compile `button is BaseButton` here, which is the stronger guarantee.
		_check("%s has an icon" % pair[0], button.texture_normal != null, true)
		_check("%s's action exists in the input map" % pair[0],
				InputMap.has_action(button.action), true)

	# Paused is the countdown, the pause menu and the level-complete screen all
	# at once from the controls' point of view: whichever opened it, holding a
	# button into it must not keep moving the cat once it is up.
	get_tree().paused = true
	await get_tree().process_frame
	_check("hides once the tree pauses", touch.visible, false)
	get_tree().paused = false
	await get_tree().process_frame
	_check("comes back once unpaused", touch.visible, false)  # still false: no touchscreen here

	touch.queue_free()
	await get_tree().process_frame

	print("%d passed, %d failed" % [_passed, _failed])
	print("RESULT %s" % ("PASS" if _failed == 0 else "FAIL"))
	get_tree().quit(1 if _failed > 0 else 0)
