extends Node
## Drives the real menu / completion / leaderboard scenes against the LOCAL
## stack, to check the wiring rather than just the client.
##
## Run: godot --headless --path . res://tests/e2e_flow.tscn
##
## This runs as a SCENE, not with --script. Godot only registers autoload
## *identifiers* (`Supabase`, `Leaderboard`, ...) when a project is actually
## running, so under --script any script that names one fails to compile.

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
	await get_tree().process_frame
	await get_tree().process_frame
	return scene


func _close(scene: Node) -> void:
	scene.queue_free()
	await get_tree().process_frame


func _ready() -> void:
	await get_tree().process_frame

	if not SupabaseConfig.url().begins_with("http://127.0.0.1"):
		print("REFUSING: not pointed at the local stack")
		get_tree().quit(1)
		return

	await Supabase.sign_out()
	Leaderboard.clear()

	# ------------------------------------------------ signed out, start menu
	var menu: Node = await _open("res://ui/start_menu.tscn")
	_check("account button invites sign-in",
			menu.get_node("%AccountButton").text, "Sign In")
	_check("profile hidden while signed out",
			menu.get_node("%ProfileButton").visible, false)
	_check("guest is told the cat needs an account",
			str(menu.get_node("%AccountStatus").text).contains("choose your cat"), true)
	_check("status explains offline play",
			str(menu.get_node("%AccountStatus").text).contains("offline"), true)
	await _close(menu)

	# ------------------------------------------------ signed out, the two tabs
	var lb: Node = await _open("res://ui/leaderboard_screen.tscn")
	_check("signed out opens the local tab",
			lb.get_node("%LocalButton").button_pressed, true)
	await lb._show_source(Leaderboard.Source.GLOBAL)
	_check("global tab tells you to sign in",
			str(lb.get_node("%EmptyLabel").text).contains("Sign in"), true)
	await _close(lb)

	# ------------------------------------------------ sign up via the screen
	# Driven through auth_screen rather than calling Supabase directly, because
	# the screen is where the interesting mistakes live.
	var stamp := str(Time.get_unix_time_from_system()).replace(".", "")
	var crypto := Crypto.new()
	var password := "Aa1!%s" % Marshalls.raw_to_base64(crypto.generate_random_bytes(18))

	var auth: Node = await _open("res://ui/auth_screen.tscn")
	for _i in 30:  # the settings read is a real request
		await get_tree().process_frame
	_check("Google sign-in hidden where it is switched off",
			auth.get_node("%GoogleButton").visible, false)
	# Supabase allows codes of 6 to 10 digits and the hosted length is a dashboard
	# setting. A box capped at 6 once cut an 8-digit code short with no warning.
	_check("code box takes the longest code Supabase can send",
			auth.get_node("%CodeEdit").max_length, 10)
	auth.get_node("%EmailEdit").text = "not-an-email"
	auth.get_node("%PasswordEdit").text = password
	await auth._attempt(true)
	_check("bad email refused before any request",
			str(auth.get_node("%MessageLabel").text).contains("email address"), true)

	auth.get_node("%EmailEdit").text = "flow+%s@example.test" % stamp
	auth.get_node("%PasswordEdit").text = "alllowercase"
	await auth._attempt(true)
	_check("password policy refused before any request",
			str(auth.get_node("%MessageLabel").text).contains("capital letter"), true)

	auth.get_node("%PasswordEdit").text = password
	await auth._attempt(true)
	_check("sign-up leaves the screen awaiting a code",
			auth.get_node("%VerifyBox").visible, true)
	_check("credential fields are put away",
			auth.get_node("%CredentialsBox").visible, false)
	_check("password field cleared after use",
			auth.get_node("%PasswordEdit").text, "")

	var mail := MailpitProbe.new(self)
	var code := await mail.code_for("flow+%s@example.test" % stamp)
	auth.get_node("%CodeEdit").text = code
	await auth._submit_code()
	_check("verified from the screen", Supabase.email_verified(), true)
	_check("sign-out button appears", auth.get_node("%SignOutButton").visible, true)
	await _close(auth)

	var menu2: Node = await _open("res://ui/start_menu.tscn")
	# Verified means there is nothing left to do on the account screen, so the
	# button goes away entirely and sign-out moves onto the menu.
	_check("account button hidden once verified",
			menu2.get_node("%AccountButton").visible, false)
	_check("sign out offered on the menu",
			menu2.get_node("%SignOutButton").visible, true)
	_check("profile offered once signed in",
			menu2.get_node("%ProfileButton").visible, true)
	_check("sign-in hint gone once signed in",
			str(menu2.get_node("%AccountStatus").text).contains("choose your cat"), false)
	_check("menu shows the verified badge",
			str(menu2.get_node("%AccountStatus").text).contains("[verified]"), true)
	await _close(menu2)

	# ------------------------------------------------ finish a plausible run
	RunState.begin_run()
	var splits: Array[float] = [31.0, 34.0, 33.0, 20.0, 15.0]
	# The pickups each level actually holds. This used to read [2, 2, 3, 2, 2]
	# from before the levels were widened, which is why nothing here noticed that
	# the server was refusing every real run for reporting 18 instead of 11.
	# tests/collectible_count.gd now checks these against the scenes themselves.
	var pickups: Array[int] = [3, 3, 4, 4, 4]
	for i in splits.size():
		RunState.run_seconds += splits[i]
		RunState.finish_level(splits[i], pickups[i])
	# Deaths, which the run clock counts and the splits do not. The server now
	# accepts a total above the sum for exactly this reason.
	RunState.run_seconds += 24.0
	_check("run totals the pickups the server expects",
			RunState.total_collectibles(), RunState.RUN_COLLECTIBLES)

	var done: Node = await _open("res://ui/completion_screen.tscn")
	done.get_node("%NameEdit").text = "Mittens"
	await done._submit()
	var result: String = str(done.get_node("%ResultLabel").text)
	print("        result line: %s" % result)
	_check("posted to the global board", result.contains("global"), true)
	_check("submit button locked after posting",
			done.get_node("%SubmitButton").disabled, true)
	await _close(done)

	# ------------------------------------------------ it shows on the board
	var lb2: Node = await _open("res://ui/leaderboard_screen.tscn")
	for _i in 60:
		if lb2.get_node("%EntryGrid").visible:
			break
		await get_tree().process_frame
	_check("global grid is showing", lb2.get_node("%EntryGrid").visible, true)
	_check("subtitle says worldwide",
			str(lb2.get_node("%Subtitle").text).contains("worldwide"), true)

	var names: PackedStringArray = []
	for child in lb2.get_node("%EntryGrid").get_children():
		if child is Label:
			names.append((child as Label).text)
	_check("Mittens is on the global board", names.has("Mittens"), true)
	await _close(lb2)

	# ------------------------------------------------ tidy up after ourselves
	await Supabase.sign_out()
	Leaderboard.clear()

	print("RESULT %s" % ("PASS" if _fails == 0 else "FAIL (%d)" % _fails))
	get_tree().quit(1 if _fails > 0 else 0)
