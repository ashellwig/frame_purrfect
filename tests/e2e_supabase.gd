extends Node
## Throwaway end-to-end check of the Supabase client against the LOCAL stack.
## Run: godot --headless --path . res://tests/e2e_supabase.tscn

var _fails: int = 0


func _check(label: String, got: Variant, want: Variant) -> void:
	if got == want:
		print("pass  %s -- %s" % [label, got])
	else:
		_fails += 1
		print("FAIL  %s -- got %s, wanted %s" % [label, got, want])


func _ready() -> void:
	await get_tree().process_frame
	var api: Node = Supabase
	print("target  = %s" % SupabaseConfig.url())

	if not SupabaseConfig.url().begins_with("http://127.0.0.1"):
		print("REFUSING: not pointed at the local stack")
		get_tree().quit(1)
		return

	# Unique per run so repeated runs do not collide on the local stack.
	var stamp := str(Time.get_unix_time_from_system()).replace(".", "")
	var test_email := "runner+%s@example.test" % stamp
	var crypto := Crypto.new()
	var test_password := "Aa1!%s" % Marshalls.raw_to_base64(crypto.generate_random_bytes(18))

	# -------------------------------------------------- signed out means locked out
	# Explicit, because the session persists to user:// and whatever ran before
	# this may have left one behind.
	await api.sign_out()
	var denied: Dictionary = await api.select_rows("runs?select=*")
	_check("signed out cannot read the board", denied["ok"], false)

	# -------------------------------------------------- sign up and verify
	# Confirmations are on, so signing up alone leaves you signed out. The probe
	# reads the emailed code out of Mailpit, exactly as a player would retype it.
	var mail := MailpitProbe.new(self)
	var signup_error: String = await mail.register_verified(test_email, test_password)
	_check("sign up and verify succeeds", signup_error, "")
	_check("signed in after sign up", api.is_signed_in(), true)
	_check("email remembered", api.email(), test_email)

	# -------------------------------------------------- read the empty board
	var board: Dictionary = await api.select_rows("runs?select=display_name,total_time")
	_check("signed in can read the board", board["ok"], true)

	# -------------------------------------------------- submit a legitimate run
	var good: Dictionary = await api.call_function("submit_run", {
		"p_name": "Mittens",
		"p_total": 131.75,
		"p_splits": [30.5, 33.25, 33.0, 20.0, 15.0],
		"p_collectibles": 11,
	})
	_check("valid run accepted", good["ok"], true)
	_check("ranked first", good["data"], 1)

	# -------------------------------------------------- the board now has it
	var after: Dictionary = await api.select_rows(
			"runs?select=display_name,total_time&order=total_time.asc")
	_check("board read back", after["ok"], true)
	if after["ok"] and after["data"] is Array and (after["data"] as Array).size() > 0:
		var first: Dictionary = (after["data"] as Array)[0]
		_check("name on the board", first.get("display_name"), "Mittens")
	else:
		_fails += 1
		print("FAIL  board came back empty")

	# -------------------------------------------------- cheating is refused
	# From a FRESH account. Submitting this from the account above would hit
	# the 10s rate limit first and prove nothing about the validation itself.
	await api.sign_out()
	var second_error: String = await mail.register_verified(
			"runner+%s-b@example.test" % stamp, test_password)
	_check("second account created", second_error, "")

	var forged: Dictionary = await api.call_function("submit_run", {
		"p_name": "Hax",
		"p_total": 0.5,
		"p_splits": [0.1, 0.1, 0.1, 0.1, 0.1],
		"p_collectibles": 11,
	})
	_check("forged run rejected", forged["ok"], false)
	_check("rejected by validation, not the rate limit",
			str(forged["error"]).contains("below the floor"), true)
	print("        reason: %s" % forged["error"])

	# -------------------------------------------------- session survives a reload
	var saved_id: String = api.user_id()
	api._access_token = ""
	var refreshed: String = await api.refresh_session()
	_check("token refresh works", refreshed, "")
	_check("same user after refresh", api.user_id(), saved_id)

	# -------------------------------------------------- sign out
	await api.sign_out()
	_check("signed out", api.is_signed_in(), false)
	var after_out: Dictionary = await api.select_rows("runs?select=*")
	_check("locked out again after sign out", after_out["ok"], false)

	print("RESULT %s" % ("PASS" if _fails == 0 else "FAIL (%d)" % _fails))
	get_tree().quit(1 if _fails > 0 else 0)
