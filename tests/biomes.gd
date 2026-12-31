extends Node

const LEVELS := [
	["one", "forest"], ["two", "forest"], ["three", "forest"],
	["four", "downtown"], ["five", "ice"],
]
const CAT := preload("res://actors/cat/cat.tscn")
const ATLAS_NAMES := ["tileset", "slopes", "slopes_flipped"]

var failures: int = 0


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	await get_tree().process_frame
	var dry_traction: float = _check_level("one", "forest")
	for index in range(1, LEVELS.size() - 1):
		_check(_check_level(LEVELS[index][0], LEVELS[index][1]) == dry_traction,
				"level %s uses normal traction" % LEVELS[index][0])
	var ice_traction: float = _check_level("five", "ice")

	var dry: Vector2 = await _measure_traction(dry_traction)
	var ice: Vector2 = await _measure_traction(ice_traction)
	print("Horizontal velocity after 10 ticks (release / reverse): dry %s, ice %s" % [dry, ice])
	_check(is_zero_approx(dry.x) and ice.x > 50.0, "ice slides farther on release")
	_check(ice.y > dry.y + 50.0, "ice preserves momentum when reversing")

	print("RESULT %s" % ("PASS" if failures == 0 else "FAIL"))
	get_tree().quit(0 if failures == 0 else 1)


func _check_level(level_name: String, biome: String) -> float:
	var path := "res://levels/level_%s.tscn" % level_name
	var world: Node = (load(path) as PackedScene).instantiate()
	var layer: TileMapLayer = world.get_node("LevelTileMap")
	var original := layer.tile_set
	var cells := layer.get_used_cells()
	world.set("level_tile_map", layer)
	world.call("_apply_biome")

	var backdrop: TextureRect = world.get_node("Backdrop/Sky")
	_check(backdrop.texture.resource_path == "res://art/biomes/%s/background.png" % biome,
			"%s uses its biome backdrop" % level_name)
	_check(layer.get_used_cells() == cells, "%s keeps its placed tiles" % level_name)
	for source_id in ATLAS_NAMES.size():
		var before := original.get_source(source_id) as TileSetAtlasSource
		var after := layer.tile_set.get_source(source_id) as TileSetAtlasSource
		var expected := "res://art/biomes/%s/%s.png" % [biome, ATLAS_NAMES[source_id]]
		_check(after.texture.resource_path == expected, "%s uses %s" % [level_name, expected])
		_check(before.texture.resource_path.begins_with("res://levels/"), "original atlas stays intact")
		_check(_same_atlas_collision(before, after), "%s keeps its collision polygons" % expected)

	var traction: float = world.get_node("Cat").ground_traction
	world.free()
	return traction


func _same_atlas_collision(before: TileSetAtlasSource, after: TileSetAtlasSource) -> bool:
	if before.get_tiles_count() != after.get_tiles_count():
		return false
	for index in before.get_tiles_count():
		var coords := before.get_tile_id(index)
		if not after.has_tile(coords):
			return false
		var a := before.get_tile_data(coords, 0)
		var b := after.get_tile_data(coords, 0)
		var polygons := a.get_collision_polygons_count(0)
		if polygons != b.get_collision_polygons_count(0):
			return false
		for polygon in polygons:
			if a.get_collision_polygon_points(0, polygon) != b.get_collision_polygon_points(0, polygon):
				return false
	return true


func _measure_traction(traction: float) -> Vector2:
	var fixture := Node2D.new()
	add_child(fixture)
	var floor_body := StaticBody2D.new()
	var shape := CollisionShape2D.new()
	var platform := RectangleShape2D.new()
	platform.size = Vector2(1000, 20)
	shape.shape = platform
	floor_body.add_child(shape)
	floor_body.position.y = 80.0
	fixture.add_child(floor_body)

	var cat := CAT.instantiate() as CharacterBody2D
	cat.set("ground_traction", traction)
	fixture.add_child(cat)
	await _ticks(40)
	_check(cat.is_on_floor(), "cat lands on the test platform")

	Input.action_press("move_right")
	await _ticks(24)
	Input.action_release("move_right")
	await _ticks(10)
	var released := cat.velocity.x

	Input.action_press("move_right")
	await _ticks(24)
	Input.action_release("move_right")
	Input.action_press("move_left")
	await _ticks(10)
	var reversed := cat.velocity.x
	Input.action_release("move_left")
	fixture.free()
	return Vector2(released, reversed)


func _ticks(count: int) -> void:
	for tick in count:
		await get_tree().physics_frame


func _check(passed: bool, message: String) -> void:
	if not passed:
		failures += 1
		push_error(message)
