extends Node
## Full email-verification flow against the LOCAL stack, reading the real code
## out of Mailpit, which is where `supabase start` catches outgoing mail.
##
## Run: godot --headless --path . res://tests/e2e_verify.tscn

const MAILPIT := "http://127.0.0.1:54324"

var _fails: int = 0


func _check(label: String, got: Variant, want: Variant) -> void:
	if got == want:
		print("pass  %s -- %s" % [label, got])
	else:
		_fails += 1
		print("FAIL  %s -- got %s, wanted %s" % [label, got, want])


func _get_json(url: String) -> Variant:
	var http := HTTPRequest.new()
	add_child(http)
	if http.request(url) != OK:
		http.queue_free()
		return null
	var outcome: Array = await http.request_completed
	http.queue_free()
	if outcome[0] != HTTPRequest.RESULT_SUCCESS:
		return null
	return JSON.parse_string((outcome[3] as PackedByteArray).get_string_from_utf8())


## Pull the six-digit code out of the newest message for `address`.
func _code_for(address: String) -> String:
	for _attempt in 30:
		var listing: Variant = await _get_json("%s/api/v1/messages?limit=30" % MAILPIT)
		if listing is Dictionary:
			for message: Variant in (listing as Dictionary).get("messages", []):
				if not message is Dictionary:
					continue
				var to_matches := false
				for recipient: Variant in (message as Dictionary).get("To", []):
					if recipient is Dictionary \
							and str((recipient as Dictionary).get("Address", "")) == address:
						to_matches = true
				if not to_matches:
					continue
				var body: Variant = await _get_json(
						"%s/api/v1/message/%s" % [MAILPIT, (message as Dictionary)["ID"]])
				if body is Dictionary:
					var text := "%s %s" % [
						str((body as Dictionary).get("Text", "")),
						str((body as Dictionary).get("HTML", "")),
					]
					var found := RegEx.create_from_string(r"\b(\d{6})\b").search(text)
					if found != null:
						return found.get_string(1)
		await get_tree().process_frame
	return ""


func _ready() -> void:
	await get_tree().process_frame

	if not SupabaseConfig.url().begins_with("http://127.0.0.1"):
		print("REFUSING: not pointed at the local stack")
		get_tree().quit(1)
		return

	# ---------------------------------------------- password policy (no network)
	var policy := {
		"Abc1!": "password needs at least 8 characters",
		"abcdefg1!": "password needs a capital letter",
		"ABCDEFG1!": "password needs a lowercase letter",
		"Abcdefgh!": "password needs a number",
		"Abcdefgh1": "password needs a symbol, such as !",
		"Abcdefg1!": "",
	}
	var screen_script: GDScript = load("res://ui/auth_screen.gd")
	for candidate: String in policy:
		_check("policy: %s" % candidate,
				screen_script.password_problem(candidate), policy[candidate])

	# ---------------------------------------------- sign up needs confirming
	await Supabase.sign_out()
	var stamp := str(Time.get_unix_time_from_system()).replace(".", "")
	var address := "verify+%s@example.test" % stamp
	var password := "Abcdefg1!%s" % stamp.substr(0, 4)

	_check("sign up accepted", await Supabase.sign_up(address, password), "")
	_check("no session until confirmed", Supabase.is_signed_in(), false)
	_check("address remembered for the code screen", Supabase.pending_email, address)

	# ---------------------------------------------- the email carries a code
	var code := await _code_for(address)
	_check("a 6-digit code arrived by email", code.length(), 6)
	print("        code: %s" % code)

	# ---------------------------------------------- a wrong code is refused
	var wrong := "000000" if code != "000000" else "111111"
	var wrong_result := await Supabase.verify_email_code(address, wrong)
	_check("wrong code refused", wrong_result.is_empty(), false)
	_check("still signed out after a wrong code", Supabase.is_signed_in(), false)

	# ---------------------------------------------- the right one signs us in
	_check("code accepted", await Supabase.verify_email_code(address, code), "")
	_check("signed in after verifying", Supabase.is_signed_in(), true)
	_check("marked verified", Supabase.email_verified(), true)
	_check("pending address cleared", Supabase.pending_email, "")

	# ---------------------------------------------- the menu reflects it
	var menu: Node = (load("res://ui/start_menu.tscn") as PackedScene).instantiate()
	get_tree().root.add_child(menu)
	await get_tree().process_frame
	await get_tree().process_frame
	_check("menu shows the verified badge",
			str(menu.get_node("%AccountStatus").text).contains("[verified]"), true)
	_check("menu shows the email",
			str(menu.get_node("%AccountStatus").text).contains(address), true)
	_check("sign out offered on the menu", menu.get_node("%SignOutButton").visible, true)
	_check("no account button needed once verified",
			menu.get_node("%AccountButton").visible, false)
	menu.queue_free()
	await get_tree().process_frame

	# ---------------------------------------------- a weak password is refused
	# by the SERVER too, not just the screen.
	await Supabase.sign_out()
	var weak := await Supabase.sign_up("weak+%s@example.test" % stamp, "abcdefghij")
	_check("server rejects a weak password", weak.is_empty(), false)
	print("        server said: %s" % weak)

	await Supabase.sign_out()
	print("RESULT %s" % ("PASS" if _fails == 0 else "FAIL (%d)" % _fails))
	get_tree().quit(1 if _fails > 0 else 0)
