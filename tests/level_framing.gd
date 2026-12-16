extends Node
## Check that every level's room is at least as big as the viewport.
##
## Run with:
##   /Applications/Godot.app/Contents/MacOS/Godot --headless --path . tests/level_framing.tscn
##
## `levels/world.gd::_frame_camera()` clamps the camera to the tilemap's used rect. If
## that rect is smaller than the viewport on an axis, the camera cannot fill the
## frame on that axis and the clear colour -- black -- shows outside the room's
## own walls. That is what happened when the viewport went from 384x216 to
## 960x540 while the maps stayed the size they were drawn at: the viewport grew
## 2.5x but the tiles only grew 2x, so the camera started asking for 30.00 x
## 16.88 tiles from maps drawn for 24 x 13.5.
##
## A level may be larger than the viewport -- three and five scroll sideways,
## four scrolls up -- it just may not be smaller.
##
## It also fails a level whose `LevelTileMap` is empty. Level one used to carry
## its terrain on a second, instanced layer called `LevelTileMap2`, which left
## `levels/world.gd` reading the empty inherited one, bailing out, and setting no
## camera limits at all.

const LEVELS := [
	"res://levels/level_one.tscn",
	"res://levels/level_two.tscn",
	"res://levels/level_three.tscn",
	"res://levels/level_four.tscn",
	"res://levels/level_five.tscn",
]


func _ready() -> void:
	var view := Vector2(
			float(ProjectSettings.get_setting("display/window/size/viewport_width")),
			float(ProjectSettings.get_setting("display/window/size/viewport_height"))
	)
	print("viewport %dx%d" % [view.x, view.y])

	var bad: int = 0
	for path: String in LEVELS:
		bad += _check(path, view)

	print("RESULT %s" % ("PASS" if bad == 0 else "FAIL (%d)" % bad))
	get_tree().quit(1 if bad > 0 else 0)


func _check(path: String, view: Vector2) -> int:
	var root: Node = (load(path) as PackedScene).instantiate()
	var layers: Array[TileMapLayer] = []
	_collect(root, layers)

	var problems: Array[String] = []
	var named: TileMapLayer = null
	for layer: TileMapLayer in layers:
		if layer.name == "LevelTileMap":
			named = layer
		elif layer.get_used_cells().size() > 0:
			problems.append("terrain on '%s', which levels/world.gd does not read" % layer.name)

	if named == null:
		problems.append("no LevelTileMap")
		root.free()
		return _report(path, Vector2i.ZERO, Vector2i.ZERO, problems)

	var used := named.get_used_rect()
	var cell := named.tile_set.tile_size if named.tile_set else Vector2i.ZERO
	var span := Vector2(used.size.x * cell.x, used.size.y * cell.y)

	if used.size == Vector2i.ZERO:
		problems.append("LevelTileMap is empty, so the camera gets no limits")
	else:
		if span.x < view.x:
			problems.append("%d px wide, viewport is %d" % [span.x, view.x])
		if span.y < view.y:
			problems.append("%d px tall, viewport is %d" % [span.y, view.y])

	root.free()
	return _report(path, used.size, cell, problems)


func _report(
		path: String,
		size: Vector2i,
		cell: Vector2i,
		problems: Array[String]
) -> int:
	var mark: String = "ok  " if problems.is_empty() else "FAIL"
	print("%s %-26s %2dx%-2d tiles  %dx%d px" % [
		mark, path.get_file(), size.x, size.y, size.x * cell.x, size.y * cell.y,
	])
	for problem: String in problems:
		print("       %s" % problem)
	return 0 if problems.is_empty() else 1


func _collect(node: Node, out: Array[TileMapLayer]) -> void:
	if node is TileMapLayer:
		out.append(node as TileMapLayer)
	for child: Node in node.get_children():
		_collect(child, out)
