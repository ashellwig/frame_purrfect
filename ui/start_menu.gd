extends CenterContainer


@onready var start_game_button: Button = %StartGameButton
@onready var account_button: Button = %AccountButton
@onready var profile_button: Button = %ProfileButton
@onready var sign_out_button: Button = %SignOutButton
@onready var account_status: Label = %AccountStatus

const VERIFIED_COLOUR := Color(0.6, 0.85, 0.6)
const UNVERIFIED_COLOUR := Color(0.9, 0.75, 0.45)
const OFFLINE_COLOUR := Color(0.45, 0.45, 0.5)

## The coat picker lives on the Profile screen, which is account-only, so a
## guest is told why they cannot change their cat rather than left to wonder.
const SIGN_IN_FOR_COAT := "sign in to choose your cat"


func _ready() -> void:
	Audio.play_music(Audio.MENU_MUSIC)
	# Reached from the leaderboard or completion screen via fade_to_black, which
	# leaves the overlay opaque; without this the menu sits behind black.
	LevelTransition.fade_from_black()
	_refresh_account()
	start_game_button.grab_focus()


func _refresh_account() -> void:
	sign_out_button.visible = Supabase.is_signed_in()
	# The profile is an account screen: a bio and linked sign-ins need someone
	# signed in, so it is not offered to a guest.
	profile_button.visible = Supabase.is_signed_in()

	if not Supabase.is_signed_in():
		account_button.visible = true
		# A half-finished sign-up is worth saying out loud, or the code email
		# looks like it went nowhere.
		if Supabase.pending_email.is_empty():
			account_button.text = "Sign In"
			_set_status("playing offline -- scores stay on this machine\n%s"
					% SIGN_IN_FOR_COAT, OFFLINE_COLOUR)
		else:
			account_button.text = "Enter Code"
			_set_status("%s -- awaiting verification\n%s"
					% [Supabase.pending_email, SIGN_IN_FOR_COAT], UNVERIFIED_COLOUR)
		return

	if Supabase.email_verified():
		# Nothing left to do on the account screen, so it is not offered.
		account_button.visible = false
		_set_status("%s  [verified]" % Supabase.email(), VERIFIED_COLOUR)
	else:
		account_button.visible = true
		account_button.text = "Verify Email"
		_set_status("%s  [not verified]" % Supabase.email(), UNVERIFIED_COLOUR)


func _set_status(text: String, colour: Color) -> void:
	account_status.text = text
	account_status.add_theme_color_override("font_color", colour)


## Sign out without leaving the menu.
func _on_sign_out_button_pressed() -> void:
	sign_out_button.disabled = true
	await Supabase.sign_out()
	sign_out_button.disabled = false
	_refresh_account()
	start_game_button.grab_focus()


## Handle interaction with the start menu's "Start Game" button
## and begins the game at Level One.
func _on_start_game_button_pressed() -> void:
	# A fresh run: drop the previous playthrough's times and fish counts.
	RunState.begin_run()
	await LevelTransition.fade_to_black()
	get_tree().change_scene_to_file("res://levels/level_one.tscn")


## Show the leaderboard on pressing the "LeaderboardButton".
func _on_leaderboard_button_pressed() -> void:
	await LevelTransition.fade_to_black()
	get_tree().change_scene_to_file("res://ui/leaderboard_screen.tscn")


## Sign in, or manage the account if already signed in.
func _on_account_button_pressed() -> void:
	await LevelTransition.fade_to_black()
	get_tree().change_scene_to_file("res://ui/auth_screen.tscn")


## Open the profile. Only offered while signed in; see `_refresh_account()`.
func _on_profile_button_pressed() -> void:
	await LevelTransition.fade_to_black()
	get_tree().change_scene_to_file("res://ui/profile_screen.tscn")


## Handle interaction with the start menu's "Quit" button and exits the game.
func _on_quit_button_pressed() -> void:
	get_tree().quit()
