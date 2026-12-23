extends Control
## Email and password sign-in, so a run can be posted to the global board.
##
## Deliberately skippable: the game is fully playable signed out, and a run is
## always kept on the local board either way. This screen exists to opt in, not
## to gate the game behind an account.
##
## Three states, because signing up no longer ends in a session -- the address
## has to be confirmed with an emailed code first.

enum Mode {
	## Signed out, collecting an email and password.
	CREDENTIALS,
	## An address is awaiting its six-digit code.
	VERIFY,
	## Signed in; nothing to do but sign out.
	ACCOUNT,
}

const OK_COLOUR := Color(0.6, 0.85, 0.6)
const ERROR_COLOUR := Color(0.95, 0.55, 0.55)

## Mirrors the server's `password_requirements` setting. Validating here as well
## is purely so the player gets told before a round trip -- the server is still
## the one that decides.
const MIN_PASSWORD_LENGTH := 8

@onready var subtitle: Label = %Subtitle
@onready var credentials_box: VBoxContainer = %CredentialsBox
@onready var email_edit: LineEdit = %EmailEdit
@onready var password_edit: LineEdit = %PasswordEdit
@onready var sign_in_button: Button = %SignInButton
@onready var sign_up_button: Button = %SignUpButton
@onready var google_button: Button = %GoogleButton
@onready var or_label: Label = %OrLabel
@onready var verify_box: VBoxContainer = %VerifyBox
@onready var code_label: Label = %CodeLabel
@onready var code_edit: LineEdit = %CodeEdit
@onready var verify_button: Button = %VerifyButton
@onready var resend_button: Button = %ResendButton
@onready var cancel_verify_button: Button = %CancelVerifyButton
@onready var message_label: Label = %MessageLabel
@onready var sign_out_button: Button = %SignOutButton
@onready var back_button: Button = %BackButton
@onready var backend_hint: Label = %BackendHint

var _mode: Mode = Mode.CREDENTIALS
var _keyboard: KeyboardDismiss


func _ready() -> void:
	Audio.play_music(Audio.MENU_MUSIC)
	LevelTransition.fade_from_black()
	message_label.hide()
	# Every field on this screen opens the phone's keyboard, and tapping the
	# labels or the space around them focuses nothing, so without this there is
	# no way to put it away again. See ui/keyboard_dismiss.gd.
	_keyboard = KeyboardDismiss.watching(
			[email_edit, password_edit, code_edit] as Array[Control])
	add_child(_keyboard)
	_show_backend()
	_refresh()
	_offer_google()


func _current_mode() -> Mode:
	if Supabase.is_signed_in():
		return Mode.ACCOUNT
	if not Supabase.pending_email.is_empty():
		return Mode.VERIFY
	return Mode.CREDENTIALS


func _refresh() -> void:
	_mode = _current_mode()

	# Whole sections are shown or hidden together. Toggling the fields alone
	# would leave their labels behind, captioning nothing.
	credentials_box.visible = _mode == Mode.CREDENTIALS
	verify_box.visible = _mode == Mode.VERIFY
	sign_out_button.visible = _mode == Mode.ACCOUNT

	match _mode:
		Mode.ACCOUNT:
			var badge := "verified" if Supabase.email_verified() else "not verified"
			subtitle.text = "%s\n%s" % [Supabase.email(), badge]
			sign_out_button.grab_focus()
		Mode.VERIFY:
			subtitle.text = "Almost there"
			code_label.text = "Enter the code sent to %s" % Supabase.pending_email
			code_edit.text = ""
			code_edit.grab_focus()
		_:
			subtitle.text = "Sign in to post to the global board"
			email_edit.grab_focus()


## Say which backend this build talks to.
##
## Running from the editor uses the local stack, whose mail is caught by Mailpit
## and never leaves the machine -- which looks exactly like a broken sign-up if
## you are waiting on a real inbox. Saying so on screen is cheaper than
## rediscovering it.
func _show_backend() -> void:
	if SupabaseConfig.use_local():
		backend_hint.text = "local backend -- codes go to Mailpit on 127.0.0.1:54324, not your inbox"
	else:
		backend_hint.text = "cloud backend -- codes go to your inbox"


func _say(text: String, is_error: bool) -> void:
	message_label.text = text
	message_label.add_theme_color_override(
			"font_color", ERROR_COLOUR if is_error else OK_COLOUR)
	message_label.show()


## Block the buttons while a request is in flight, so an impatient player cannot
## fire three sign-ups by mashing the button.
func _set_busy(busy: bool) -> void:
	for button: Button in [sign_in_button, sign_up_button, google_button,
			verify_button, resend_button, cancel_verify_button, sign_out_button,
			back_button]:
		button.disabled = busy


## Why this password is unacceptable, or "" if it is fine.
##
## Reported as one specific complaint rather than restating the whole rule, so
## the player can see which part they missed.
static func password_problem(password: String) -> String:
	if password.length() < MIN_PASSWORD_LENGTH:
		return "password needs at least %d characters" % MIN_PASSWORD_LENGTH

	var has_lower := false
	var has_upper := false
	var has_digit := false
	var has_symbol := false
	for character in password:
		var code := character.unicode_at(0)
		if character.to_lower() != character.to_upper():
			# A cased letter: which case decides.
			if character == character.to_lower():
				has_lower = true
			else:
				has_upper = true
		elif code >= 48 and code <= 57:
			has_digit = true
		elif code > 32:
			# Anything printable that is neither a letter nor a digit.
			has_symbol = true

	if not has_lower:
		return "password needs a lowercase letter"
	if not has_upper:
		return "password needs a capital letter"
	if not has_digit:
		return "password needs a number"
	if not has_symbol:
		return "password needs a symbol, such as !"
	return ""


func _validate(account_email: String, password: String) -> String:
	if account_email.is_empty() or not account_email.contains("@"):
		return "that does not look like an email address"
	return password_problem(password)


func _attempt(creating: bool) -> void:
	var account_email := email_edit.text.strip_edges()
	var password := password_edit.text

	# Only a new password has to satisfy the policy. Demanding it on sign-in
	# would lock out anyone who registered under an older, looser rule.
	var problem := ""
	if account_email.is_empty() or not account_email.contains("@"):
		problem = "that does not look like an email address"
	elif creating:
		problem = password_problem(password)
	elif password.is_empty():
		problem = "enter your password"
	if not problem.is_empty():
		_say(problem, true)
		return

	_keyboard.close()
	_set_busy(true)
	_say("Working...", false)
	# Written as an if rather than a ternary: `await (a() if c else b())` puts
	# the await on the ternary's result, so GDScript rejects it -- both branches
	# would have been called without one.
	var error := ""
	if creating:
		error = await Supabase.sign_up(account_email, password)
	else:
		error = await Supabase.sign_in(account_email, password)
	_set_busy(false)

	# Never keep the password around once it has been used.
	password_edit.text = ""

	if not error.is_empty():
		_say(error, true)
		# sign_in sets pending_email when the account exists but is unconfirmed,
		# which turns a refusal into the code screen.
		if not Supabase.pending_email.is_empty():
			_refresh()
		return

	if Supabase.is_signed_in():
		_say("Signed in.", false)
	else:
		_say("We emailed you a code.", false)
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


## Hand the player off to Google and wait for them to come back.
##
## This can sit here for minutes -- a Google password, possibly a code from a
## phone -- so the buttons stay disabled and the message says where they are
## meant to be looking. Google signing in and Google signing up are the same
## action: the provider vouches for the address, so there is nothing to confirm
## and no second button to offer.
## Hidden until the backend confirms Google is switched on, so it never offers
## a button that can only end in a timeout.
func _offer_google() -> void:
	google_button.hide()
	or_label.hide()
	var enabled := await Supabase.provider_enabled("google")
	if is_inside_tree():
		google_button.visible = enabled
		or_label.visible = enabled


func _on_google_button_pressed() -> void:
	_set_busy(true)
	_say("Opening Google in your browser. Come back here when you are done.", false)

	var error := await Supabase.sign_in_with_google()
	_set_busy(false)

	if not error.is_empty():
		_say(_friendlier(error), true)
		return
	_say("Signed in as %s." % Supabase.email(), false)
	_refresh()


## Rewrite the server's phrasing where it would only puzzle a player.
static func _friendlier(error: String) -> String:
	if error.to_lower().contains("provider is not enabled"):
		return "Google sign-in is not set up on this backend yet."
	return error


func _submit_code() -> void:
	var code := code_edit.text.strip_edges()
	# 6 to 10 digits: the length is a dashboard setting on the hosted project,
	# and a box that silently cut a longer code short made sign-up impossible.
	if code.length() < 6 or not code.is_valid_int():
		_say("enter the code from the email -- numbers only", true)
		return

	_keyboard.close()
	_set_busy(true)
	_say("Checking...", false)
	var error := await Supabase.verify_email_code(Supabase.pending_email, code)
	_set_busy(false)

	if not error.is_empty():
		_say(error, true)
		code_edit.text = ""
		code_edit.grab_focus()
		return

	_say("Email verified.", false)
	_refresh()


func _on_verify_button_pressed() -> void:
	_submit_code()


func _on_code_edit_text_submitted(_text: String) -> void:
	_submit_code()


func _on_resend_button_pressed() -> void:
	_set_busy(true)
	_say("Sending...", false)
	var error := await Supabase.resend_verification(Supabase.pending_email)
	_set_busy(false)
	if error.is_empty():
		_say("Sent. Check your email again.", false)
	else:
		_say(error, true)


## Abandon a half-finished sign-up and start over with another address.
func _on_cancel_verify_button_pressed() -> void:
	Supabase.pending_email = ""
	message_label.hide()
	_refresh()


func _on_sign_out_button_pressed() -> void:
	_set_busy(true)
	await Supabase.sign_out()
	_set_busy(false)
	_say("Signed out.", false)
	_refresh()


## Return to the main menu.
func _on_back_button_pressed() -> void:
	# Leaving the scene does not close the keyboard on its own.
	_keyboard.close()
	await LevelTransition.fade_to_black()
	get_tree().change_scene_to_file("res://ui/start_menu.tscn")
