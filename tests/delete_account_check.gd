extends Node
## Check the account-deletion control, as far as it can be checked offline.
##
## Run with:
##   /Applications/Godot.app/Contents/MacOS/Godot --headless --path . tests/delete_account_check.tscn
##
## App Store Review guideline 5.1.1(v) requires that an app which lets you
## create an account lets you start deleting it from inside the app. So the
## button existing, and being reachable while signed in, is a release
## requirement and not a nicety -- which is exactly the kind of thing that gets
## quietly broken by a later layout change.
##
## What is NOT covered here: that the server actually deletes anything. That
## lives in `supabase/tests/02_test.sql`, which needs a Postgres, and in
## `tests/e2e_profile.tscn`, which needs the local stack. This suite runs
## signed out, so `delete_account()` never reaches the network.
##
## The two-press arming is the part worth pinning down. This is the only
## destructive control in the game, there is no undo, and on a phone the touch
## buttons put a fingertip near the same area.

var _passed: int = 0
var _failed: int = 0


func _ready() -> void:
	await _button_is_present_and_safe()
	await _arming_takes_two_presses()
	await _keep_it_backs_out()
	_guarded_when_signed_out()

	print("%d passed, %d failed" % [_passed, _failed])
	print("RESULT %s" % ("PASS" if _failed == 0 else "FAIL"))
	get_tree().quit(1 if _failed > 0 else 0)


func _button_is_present_and_safe() -> void:
	var screen: Node = await _open()
	var button: Button = screen.get_node("%DeleteAccountButton")
	var cancel: Button = screen.get_node("%CancelDeleteButton")

	_check("the Delete Account button exists", button != null, true)
	_check("it does not start out armed", button.text, "Delete Account")
	_check("the way out is hidden until it is armed", cancel.visible, false)

	# Signed out there is no account to delete, and the whole account section --
	# this button with it -- is hidden.
	_check("the account section is hidden while signed out",
			(screen.get_node("%AccountBox") as Control).visible, false)

	await _close(screen)


func _arming_takes_two_presses() -> void:
	var screen: Node = await _open()
	var button: Button = screen.get_node("%DeleteAccountButton")
	var cancel: Button = screen.get_node("%CancelDeleteButton")

	button.pressed.emit()
	await get_tree().process_frame

	_check("one press only arms it", button.text, "Really Delete")
	_check("and offers the way out", cancel.visible, true)
	# The important one: a player holding Enter, or double-tapping, must not be
	# carried through both steps. Focus goes to Keep It, not to the next press.
	_check("focus moves to Keep It, not to the delete button",
			cancel.has_focus(), true)
	_check("the warning says what is lost",
			str((screen.get_node("%MessageLabel") as Label).text)
					.contains("cannot be undone"), true)

	await _close(screen)


func _keep_it_backs_out() -> void:
	var screen: Node = await _open()
	var button: Button = screen.get_node("%DeleteAccountButton")
	var cancel: Button = screen.get_node("%CancelDeleteButton")

	button.pressed.emit()
	await get_tree().process_frame
	cancel.pressed.emit()
	await get_tree().process_frame

	_check("Keep It disarms it", button.text, "Delete Account")
	_check("and hides itself again", cancel.visible, false)
	_check("and clears the warning",
			(screen.get_node("%MessageLabel") as Control).visible, false)

	await _close(screen)


## Signed out, the client refuses before it reaches the network.
func _guarded_when_signed_out() -> void:
	_check("not signed in, so there is nothing to sign out of",
			Supabase.is_signed_in(), false)
	# Not awaited against a live backend: signed out this returns immediately,
	# which is the branch being checked.
	var result: String = await Supabase.delete_account()
	_check("delete_account refuses without a session", result, "not signed in")


func _open() -> Node:
	var screen: Node = (load("res://ui/profile_screen.tscn") as PackedScene).instantiate()
	add_child(screen)
	await get_tree().process_frame
	await get_tree().process_frame
	return screen


func _close(screen: Node) -> void:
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
