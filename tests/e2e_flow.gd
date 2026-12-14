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
	var menu: Node = await _open("res://start_menu.tscn")
	_check("account button invites sign-in",
			menu.get_node("%AccountButton").text, "Sign In")
	_check("status explains offline play",
			str(menu.get_node("%AccountStatus").text).contains("offline"), true)
	await _close(menu)

	# ------------------------------------------------ signed out, the two tabs
	var lb: Node = await _open("res://leaderboard_screen.tscn")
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
	var password := Marshalls.raw_to_base64(crypto.generate_random_bytes(18))

	var auth: Node = await _open("res://auth_screen.tscn")
	auth.get_node("%EmailEdit").text = "not-an-email"
	auth.get_node("%PasswordEdit").text = password
	await auth._attempt(true)
	_check("bad email refused before any request",
			str(auth.get_node("%MessageLabel").text).contains("email address"), true)

	auth.get_node("%EmailEdit").text = "flow+%s@example.test" % stamp
	auth.get_node("%PasswordEdit").text = "short"
	await auth._attempt(true)
	_check("short password refused",
			str(auth.get_node("%MessageLabel").text).contains("6 characters"), true)

	auth.get_node("%PasswordEdit").text = password
	await auth._attempt(true)
	_check("account created from the screen", Supabase.is_signed_in(), true)
	_check("password field cleared after use",
			auth.get_node("%PasswordEdit").text, "")
	_check("sign-out button appears", auth.get_node("%SignOutButton").visible, true)
	await _close(auth)

	var menu2: Node = await _open("res://start_menu.tscn")
	_check("account button switches to Account",
			menu2.get_node("%AccountButton").text, "Account")
	await _close(menu2)

	# ------------------------------------------------ finish a plausible run
	RunState.begin_run()
	var splits: Array[float] = [31.0, 34.0, 33.0, 20.0, 15.0]
	var fish: Array[int] = [2, 2, 3, 2, 2]
	for i in splits.size():
		RunState.finish_level(splits[i], fish[i])
	_check("run totals 11 fish", RunState.total_collectibles(), 11)

	var done: Node = await _open("res://completion_screen.tscn")
	done.get_node("%NameEdit").text = "Mittens"
	await done._submit()
	var result: String = str(done.get_node("%ResultLabel").text)
	print("        result line: %s" % result)
	_check("posted to the global board", result.contains("global"), true)
	_check("submit button locked after posting",
			done.get_node("%SubmitButton").disabled, true)
	await _close(done)

	# ------------------------------------------------ it shows on the board
	var lb2: Node = await _open("res://leaderboard_screen.tscn")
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
