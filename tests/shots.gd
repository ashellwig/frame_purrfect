extends Node
## Renders UI and gameplay states to user:// for eyeballing. Dev tool.
func _shoot(name: String) -> void:
	for _i in 10:
		await get_tree().process_frame
	get_tree().root.get_texture().get_image().save_png("user://shot_%s.png" % name)
	print("shot %s" % name)

func _ready() -> void:
	await get_tree().process_frame
	await Supabase.sign_out()
	for item in [["res://ui/profile_screen.tscn", "profile"],
			["res://ui/start_menu.tscn", "menu"],
			["res://levels/level_four.tscn", "level"]]:
		var scene: Node = (load(item[0]) as PackedScene).instantiate()
		get_tree().root.add_child(scene)
		await _shoot(item[1])
		scene.queue_free()
		await get_tree().process_frame
	# Leave no session behind: the suites assume they start signed out.
	await Supabase.sign_out()
	get_tree().quit()
