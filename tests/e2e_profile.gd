extends Node
## Profile round-trip against the LOCAL stack, including the screen itself.
## Run: godot --headless --path . res://tests/e2e_profile.tscn

var _fails: int = 0


func _check(label: String, got: Variant, want: Variant) -> void:
	if got == want:
		print("pass  %s -- %s" % [label, got])
	else:
		_fails += 1
		print("FAIL  %s -- got %s, wanted %s" % [label, got, want])


func _open(path: String) -> Node:
	var scene: Node = (load(path) as PackedScene).instantiate()
	get_tree().root.add_child(scene)
	for _i in 4:
		await get_tree().process_frame
	return scene


func _ready() -> void:
	await get_tree().process_frame

	if not SupabaseConfig.url().begins_with("http://127.0.0.1"):
		print("REFUSING: not pointed at the local stack")
		get_tree().quit(1)
		return

	await Supabase.sign_out()

	# `Settings.coat` persists to user://settings.json through its setter, so
	# every assignment below edits the developer's own saved choice. Put it back
	# at the end: without this the suite leaves the coat on whatever it last
	# asserted, which is how a promo screenshot came out tortoiseshell after a
	# test run even though the saved setting had been orange tabby.
	var coat_before := Settings.coat

	# ------------------------------------------------ signed out: coat only
	Settings.coat = "orange_tabby"
	var anon_screen: Node = await _open("res://ui/profile_screen.tscn")
	_check("signed out hides the account section",
			anon_screen.get_node("%AccountBox").visible, false)
	_check("coat picker still works signed out",
			anon_screen.get_node("%TabbyButton").button_pressed, true)
	anon_screen.queue_free()
	await get_tree().process_frame

	# ------------------------------------------------ make a verified account
	var stamp := str(Time.get_unix_time_from_system()).replace(".", "")
	var address := "profile+%s@example.test" % stamp
	var password := "Aa1!profile%s" % stamp.substr(0, 4)
	var mail := MailpitProbe.new(self)
	_check("account ready", await mail.register_verified(address, password), "")

	# ------------------------------------------------ the trigger made a row
	var profile: Dictionary = await Supabase.get_profile()
	_check("profile exists on signup", profile["ok"], true)
	_check("bio starts empty", profile["bio"], "")
	_check("coat defaults", profile["coat"], "orange_tabby")

	# ------------------------------------------------ save and read back
	_check("save succeeds",
			await Supabase.save_profile("Falls off things professionally.",
					"tortoiseshell"), "")
	var saved: Dictionary = await Supabase.get_profile()
	_check("bio round-trips", saved["bio"], "Falls off things professionally.")
	_check("coat round-trips", saved["coat"], "tortoiseshell")

	# ------------------------------------------------ the server has limits
	var long_bio := "x".repeat(281)
	var too_long := await Supabase.save_profile(long_bio, "tortoiseshell")
	_check("server refuses an over-long bio", too_long.is_empty(), false)
	var bad_coat := await Supabase.save_profile("ok", "sphynx")
	_check("server refuses an unknown coat", bad_coat.is_empty(), false)

	# ------------------------------------------------ identities
	var providers: Array[String] = await Supabase.identities()
	_check("email identity present", providers.has("email"), true)
	_check("google not linked yet", providers.has("google"), false)

	# A real link needs Google credentials, which a test cannot have. What *can*
	# be checked is the part that would silently never work: that this endpoint
	# exists on this GoTrue version, accepts an authenticated request, and reads
	# the provider out of the query. The only thing left standing between here
	# and a working link is Google itself being enabled, and the error says so in
	# those words.
	#
	# Worth checking separately because a wrong path cannot be told apart from a
	# missing token by hand -- the auth middleware answers 403 for both, so
	# curling it proves nothing.
	var link_attempt := await Supabase.link_provider("google")
	_check("linking refuses only because Google is off, not because the route is wrong",
			link_attempt.to_lower().contains("provider is not enabled"),
			true)
	if not link_attempt.to_lower().contains("provider is not enabled"):
		print("        got instead: %s" % link_attempt)

	# ------------------------------------------------ the screen adopts it
	# The account's stored coat should win over whatever this machine had.
	Settings.coat = "orange_tabby"
	var screen: Node = await _open("res://ui/profile_screen.tscn")
	for _i in 60:
		if screen.get_node("%AccountBox").visible \
				and not str(screen.get_node("%Subtitle").text).contains("Loading"):
			break
		await get_tree().process_frame
	_check("account section shown", screen.get_node("%AccountBox").visible, true)
	_check("bio loaded into the field",
			screen.get_node("%BioEdit").text, "Falls off things professionally.")
	_check("stored coat adopted from the account", Settings.coat, "tortoiseshell")
	_check("coat buttons follow", screen.get_node("%TortieButton").button_pressed, true)
	_check("bio counter shows the limit",
			str(screen.get_node("%BioLabel").text).contains("/280"), true)
	_check("email shown",
			str(screen.get_node("%EmailLabel").text).contains(address), true)
	screen.queue_free()
	await get_tree().process_frame

	# ------------------------------------------------ change of address
	var moved := "moved+%s@example.test" % stamp
	_check("email change accepted", await Supabase.change_email(moved), "")
	# Nothing moves until the code is entered.
	_check("address unchanged until confirmed", Supabase.email(), address)
	# Secure email change is on, so BOTH addresses get a code and both have to
	# be entered -- confirming one leaves the change pending. The old address
	# has a signup code sitting in its inbox too, hence the subject filter.
	var new_code := await mail.code_for(moved, "new Frame Purrfect address")
	_check("code sent to the new address", new_code.length(), 6)
	_check("new address confirmed",
			await Supabase.verify_email_code(moved, new_code, "email_change"), "")

	var old_code := await mail.code_for(address, "new Frame Purrfect address")
	_check("code sent to the old address too", old_code.length(), 6)
	_check("old address confirmed",
			await Supabase.verify_email_code(address, old_code, "email_change"), "")
	_check("address updated", Supabase.email(), moved)

	await Supabase.sign_out()
	# Hand the developer's own saved coat back, whatever the assertions did to it.
	Settings.coat = coat_before
	_check("the suite leaves the saved coat as it found it",
			Settings.coat, coat_before)

	print("RESULT %s" % ("PASS" if _fails == 0 else "FAIL (%d)" % _fails))
	get_tree().quit(1 if _fails > 0 else 0)
