extends Node
var _shots := {
	"res://start_menu.tscn": "user://shot_menu.png",
	"res://auth_screen.tscn": "user://shot_auth.png",
	"res://leaderboard_screen.tscn": "user://shot_board.png",
}
func _ready() -> void:
	await get_tree().process_frame
	for path: String in _shots:
		var scene: Node = (load(path) as PackedScene).instantiate()
		get_tree().root.add_child(scene)
		for _i in 6:
			await get_tree().process_frame
		get_tree().root.get_texture().get_image().save_png(_shots[path])
		print("shot %s" % _shots[path])
		scene.queue_free()
		await get_tree().process_frame
	get_tree().quit()
