extends Control
## The player's own profile: coat, bio, address and linked providers.
##
## The coat is the odd one out. Everything else here needs an account, but the
## coat has to keep working signed out -- the game is playable without one, and
## picking your cat should not require an email address. So it lives in local
## `Settings` for rendering, and the profile row is treated as the source of
## truth whenever there IS an account: signing in adopts the stored coat, and
## saving writes the local choice back.

const BIO_LIMIT := 280
const OK_COLOUR := Color(0.6, 0.85, 0.6)
const ERROR_COLOUR := Color(0.95, 0.55, 0.55)

@onready var subtitle: Label = %Subtitle
@onready var tabby_button: Button = %TabbyButton
@onready var tortie_button: Button = %TortieButton
@onready var coat_preview: TextureRect = %CoatPreview
@onready var account_box: VBoxContainer = %AccountBox
@onready var bio_label: Label = %BioLabel
@onready var bio_edit: TextEdit = %BioEdit
@onready var email_label: Label = %EmailLabel
@onready var new_email_edit: LineEdit = %NewEmailEdit
@onready var change_email_button: Button = %ChangeEmailButton
@onready var linked_label: Label = %LinkedLabel
@onready var link_google_button: Button = %LinkGoogleButton
@onready var save_button: Button = %SaveButton
@onready var delete_account_button: Button = %DeleteAccountButton
@onready var cancel_delete_button: Button = %CancelDeleteButton
@onready var message_label: Label = %MessageLabel
@onready var music_button: CheckButton = %MusicButton
@onready var back_button: Button = %BackButton

var _keyboard: KeyboardDismiss

## True once Delete Account has been pressed and is waiting to be pressed again.
var _delete_armed: bool = false


func _ready() -> void:
	link_google_button.hide()
	_offer_google_link()
	Audio.play_music(Audio.MENU_MUSIC)
	LevelTransition.fade_from_black()
	message_label.hide()
	# The bio and address fields open the phone's keyboard; see
	# ui/keyboard_dismiss.gd for why tapping away is not enough on its own.
	_keyboard = KeyboardDismiss.watching(
			[bio_edit, new_email_edit] as Array[Control])
	add_child(_keyboard)
	bio_edit.text_changed.connect(_on_bio_changed)
	# ON means the music plays, so the switch matches its own label; the stored
	# setting is the inverse. Same control as the one on the pause screen, here
	# for anyone who wants it off before they start rather than mid-level.
	music_button.set_pressed_no_signal(not Settings.music_muted)
	_refresh_coat()
	await _load()


func _load() -> void:
	var signed_in := Supabase.is_signed_in()
	account_box.visible = signed_in

	if not signed_in:
		subtitle.text = "Sign in from the main menu to set a bio or link accounts.\nYour cat is saved on this machine either way."
		tabby_button.grab_focus()
		return

	email_label.text = "Email: %s" % Supabase.email()
	subtitle.text = "Loading..."
	_set_busy(true)

	var profile: Dictionary = await Supabase.get_profile()
	var providers: Array[String] = await Supabase.identities()
	_set_busy(false)

	if not bool(profile["ok"]):
		subtitle.text = "Could not load your profile."
		_say(str(profile["error"]), true)
	else:
		subtitle.text = "Signed in as %s" % Supabase.email()
		bio_edit.text = str(profile["bio"])
		# The account wins over whatever this machine had stored.
		var stored := str(profile["coat"])
		if not stored.is_empty() and stored != Settings.coat:
			Settings.coat = stored
			_refresh_coat()

	_show_providers(providers)
	_on_bio_changed()


func _show_providers(providers: Array[String]) -> void:
	if providers.is_empty():
		linked_label.text = "Linked accounts: unknown"
	else:
		linked_label.text = "Linked accounts: %s" % ", ".join(providers)
	var has_google := providers.has("google")
	link_google_button.disabled = has_google
	link_google_button.text = (
			"Google already linked" if has_google else "Link a Google account")


func _refresh_coat() -> void:
	tabby_button.set_pressed_no_signal(Settings.coat == "orange_tabby")
	tortie_button.set_pressed_no_signal(Settings.coat == "tortoiseshell")
	var sheet: Texture2D = load(Settings.coat_sheet_path())
	if sheet == null:
		return
	var atlas := AtlasTexture.new()
	atlas.atlas = sheet
	atlas.region = Rect2(0, 0, 48, 40)
	coat_preview.texture = atlas


func _say(text: String, is_error: bool) -> void:
	message_label.text = text
	message_label.add_theme_color_override(
			"font_color", ERROR_COLOUR if is_error else OK_COLOUR)
	message_label.show()


func _set_busy(busy: bool) -> void:
	for button: Button in [save_button, change_email_button, link_google_button,
			delete_account_button, cancel_delete_button, back_button]:
		button.disabled = busy
	if not busy:
		link_google_button.disabled = link_google_button.text.begins_with("Google already")


## Count down to the limit so the player is not told off only on save.
func _on_bio_changed() -> void:
	var used := bio_edit.text.length()
	bio_label.text = "Bio  (%d/%d)" % [used, BIO_LIMIT]
	bio_label.add_theme_color_override(
			"font_color",
			ERROR_COLOUR if used > BIO_LIMIT else Color(0.55, 0.55, 0.6))


func _set_coat(coat: String) -> void:
	Settings.coat = coat
	_refresh_coat()
	# Signed out there is nowhere to push it; Settings has already saved it.
	if Supabase.is_signed_in():
		_say("Press Save Profile to keep this on your account.", false)


func _on_music_button_toggled(pressed: bool) -> void:
	Settings.music_muted = not pressed


func _on_tabby_button_pressed() -> void:
	_set_coat("orange_tabby")


func _on_tortie_button_pressed() -> void:
	_set_coat("tortoiseshell")


func _on_save_button_pressed() -> void:
	if bio_edit.text.length() > BIO_LIMIT:
		_say("bio is %d characters over the limit"
				% (bio_edit.text.length() - BIO_LIMIT), true)
		return
	_keyboard.close()
	_set_busy(true)
	_say("Saving...", false)
	var error := await Supabase.save_profile(bio_edit.text, Settings.coat)
	_set_busy(false)
	_say("Saved." if error.is_empty() else error, not error.is_empty())


func _on_change_email_button_pressed() -> void:
	var wanted := new_email_edit.text.strip_edges()
	if wanted.is_empty() or not wanted.contains("@"):
		_say("that does not look like an email address", true)
		return
	if wanted == Supabase.email():
		_say("that is already your address", true)
		return

	_keyboard.close()
	_set_busy(true)
	_say("Requesting...", false)
	var error := await Supabase.change_email(wanted)
	_set_busy(false)

	if not error.is_empty():
		_say(error, true)
		return
	new_email_edit.text = ""
	# Double confirmation is on, so both addresses get a code and nothing moves
	# until they are entered. Saying so avoids the obvious "it didn't work".
	_say("Codes sent to both addresses. The change lands once you confirm.", false)


## Only offer linking where Google sign-in is switched on; see
## `Supabase.provider_enabled()`.
func _offer_google_link() -> void:
	var enabled := await Supabase.provider_enabled("google")
	if is_inside_tree():
		link_google_button.visible = enabled


func _on_link_google_button_pressed() -> void:
	_set_busy(true)
	_say("Opening Google in your browser -- come back when you are done.", false)

	var error := await Supabase.link_provider("google")
	_set_busy(false)

	if not error.is_empty():
		_say(error, true)
		return
	_say("Google linked.", false)
	# The button's own label is what `_set_busy` reads to decide whether to keep
	# it disabled, so refresh from the server rather than guessing.
	_show_providers(await Supabase.identities())


## Delete the account, after asking twice.
##
## Required by App Store Review guideline 5.1.1(v): an app that lets you create
## an account has to let you start deleting it from inside the app. It is also
## what makes PRIVACY.md honest -- the policy says the account is kept until you
## ask for it to go.
##
## Two presses rather than a modal. The button is the only destructive control
## in the game, the touch buttons put a fingertip near this area, and there is
## no undo: the server deletes the auth row and the leaderboard entry and
## profile cascade away with it. The first press arms it and says exactly what
## will be lost; the second does it. "Keep It" appears alongside so the way out
## is as obvious as the way on, and it is the button that takes focus, so
## holding Enter cannot carry a player through both steps.
func _on_delete_account_button_pressed() -> void:
	if not _delete_armed:
		_arm_delete()
		return

	_keyboard.close()
	_set_busy(true)
	_say("Deleting...", false)

	var error: String = await Supabase.delete_account()
	if not is_inside_tree():
		return
	_set_busy(false)

	if not error.is_empty():
		_disarm_delete()
		_say("Could not delete the account: %s" % error, true)
		return

	# Signed out now, so everything that needs an account has to go with it.
	account_box.visible = false
	subtitle.text = "Account deleted.\nYour cat is still saved on this machine."
	_say("Account deleted. Your runs on this machine are still here.", false)
	tabby_button.grab_focus()


func _on_cancel_delete_button_pressed() -> void:
	_disarm_delete()
	message_label.hide()


func _arm_delete() -> void:
	_delete_armed = true
	delete_account_button.text = "Really Delete"
	cancel_delete_button.visible = true
	# Focus the way out, not the way on: pressing Enter again must not finish
	# what pressing Enter started.
	cancel_delete_button.grab_focus()
	_say("This erases your account, your leaderboard entry and your profile,"
			+ " and cannot be undone. Press Really Delete to confirm.", true)


func _disarm_delete() -> void:
	_delete_armed = false
	delete_account_button.text = "Delete Account"
	delete_account_button.disabled = false
	cancel_delete_button.visible = false
	cancel_delete_button.disabled = false


func _on_back_button_pressed() -> void:
	# Leaving the scene does not close the keyboard on its own.
	_keyboard.close()
	await LevelTransition.fade_to_black()
	get_tree().change_scene_to_file("res://ui/start_menu.tscn")
