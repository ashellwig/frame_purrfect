extends Control
## Email and password sign-in, so a run can be posted to the global board.
##
## Deliberately skippable: the game is fully playable signed out, and a run is
## always kept on the local board either way. This screen exists to opt in, not
## to gate the game behind an account.

@onready var subtitle: Label = %Subtitle
@onready var email_edit: LineEdit = %EmailEdit
@onready var password_edit: LineEdit = %PasswordEdit
@onready var sign_in_button: Button = %SignInButton
@onready var sign_up_button: Button = %SignUpButton
@onready var sign_out_button: Button = %SignOutButton
@onready var message_label: Label = %MessageLabel
@onready var back_button: Button = %BackButton

const OK_COLOUR := Color(0.6, 0.85, 0.6)
const ERROR_COLOUR := Color(0.95, 0.55, 0.55)


func _ready() -> void:
	LevelTransition.fade_from_black()
	message_label.hide()
	_refresh()


func _refresh() -> void:
	var signed_in := Supabase.is_signed_in()

	# The fields and the two sign-in buttons are pointless once signed in, and
	# leaving them focusable would let the player tab into dead controls.
	for control: Control in [email_edit, password_edit, sign_in_button, sign_up_button]:
		control.visible = not signed_in
	sign_out_button.visible = signed_in

	if signed_in:
		subtitle.text = "Signed in as %s" % Supabase.email()
		sign_out_button.grab_focus()
	else:
		subtitle.text = "Sign in to post to the global board"
		email_edit.grab_focus()


func _say(text: String, is_error: bool) -> void:
	message_label.text = text
	message_label.add_theme_color_override(
			"font_color", ERROR_COLOUR if is_error else OK_COLOUR)
	message_label.show()


## Block the buttons while a request is in flight, so an impatient player cannot
## fire three sign-ups by mashing the button.
func _set_busy(busy: bool) -> void:
	sign_in_button.disabled = busy
	sign_up_button.disabled = busy
	sign_out_button.disabled = busy
	back_button.disabled = busy


func _credentials() -> Array:
	return [email_edit.text.strip_edges(), password_edit.text]


func _validate(account_email: String, password: String) -> String:
	if account_email.is_empty() or not account_email.contains("@"):
		return "that does not look like an email address"
	# Matches Supabase's own minimum, so the server is not the one to say no.
	if password.length() < 6:
		return "password needs at least 6 characters"
	return ""


func _attempt(creating: bool) -> void:
	var pair := _credentials()
	var account_email: String = pair[0]
	var password: String = pair[1]

	var problem := _validate(account_email, password)
	if not problem.is_empty():
		_say(problem, true)
		return

	_set_busy(true)
	_say("Working...", false)
	# Written as an if rather than a ternary: `await (a() if c else b())` puts
	# the await on the ternary's result, so GDScript rejects it -- both branches
	# would have been called without one.
	var error: String = ""
	if creating:
		error = await Supabase.sign_up(account_email, password)
	else:
		error = await Supabase.sign_in(account_email, password)
	_set_busy(false)

	if not error.is_empty():
		_say(error, true)
		return

	# Never keep the password around once it has been used.
	password_edit.text = ""

	if Supabase.is_signed_in():
		_say("Signed in.", false)
	else:
		# Sign-up succeeded but returned no session, which means the project has
		# email confirmation switched on.
		_say("Check your email to confirm, then sign in.", false)
	_refresh()


## Sign in to an existing account.
func _on_sign_in_button_pressed() -> void:
	_attempt(false)


## Register a new account.
func _on_sign_up_button_pressed() -> void:
	_attempt(true)


## Enter in the password field signs in, which is what it should do.
func _on_password_edit_text_submitted(_text: String) -> void:
	_attempt(false)


func _on_sign_out_button_pressed() -> void:
	_set_busy(true)
	await Supabase.sign_out()
	_set_busy(false)
	_say("Signed out.", false)
	_refresh()


## Return to the main menu.
func _on_back_button_pressed() -> void:
	await LevelTransition.fade_to_black()
	get_tree().change_scene_to_file("res://start_menu.tscn")
