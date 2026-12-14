extends Node
## Renders UI states to user:// for eyeballing. Dev tool, not a test.
func _shoot(scene: Node, name: String) -> void:
	for _i in 6:
		await get_tree().process_frame
	get_tree().root.get_texture().get_image().save_png("user://shot_%s.png" % name)
	print("shot %s" % name)

func _ready() -> void:
	await get_tree().process_frame
	await Supabase.sign_out()

	var auth: Node = (load("res://auth_screen.tscn") as PackedScene).instantiate()
	get_tree().root.add_child(auth)
	await _shoot(auth, "auth_signedout")

	# Drive it into the awaiting-a-code state.
	var stamp := str(Time.get_unix_time_from_system()).replace(".", "")
	auth.get_node("%EmailEdit").text = "shot+%s@example.test" % stamp
	auth.get_node("%PasswordEdit").text = "Aa1!shotshot"
	await auth._attempt(true)
	await _shoot(auth, "auth_verify")

	var mail := MailpitProbe.new(self)
	var code := await mail.code_for("shot+%s@example.test" % stamp)
	auth.get_node("%CodeEdit").text = code
	await auth._submit_code()
	await _shoot(auth, "auth_account")
	auth.queue_free()
	await get_tree().process_frame

	var menu: Node = (load("res://start_menu.tscn") as PackedScene).instantiate()
	get_tree().root.add_child(menu)
	await _shoot(menu, "menu_verified")
	# Leave no session behind: the suites assume they start signed out.
	await Supabase.sign_out()
	get_tree().quit()
