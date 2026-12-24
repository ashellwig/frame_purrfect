extends Node
## Check that the leaderboard's per-level time floors cannot reject a real run.
##
## Run with:
##   /Applications/Godot.app/Contents/MacOS/Godot --headless --path . tests/time_floors.tscn
##
## `submit_run()` refuses a run whose per-level time is below a floor, on the
## grounds that nobody can finish a level that fast and so the client must be
## tampered with. The floors in 0001 were written as placeholders -- the comment
## there says so, and says to set them LOW -- and they were not. Level three's
## floor was 8.0 s, a real playthrough finished it in 6.101 s, and the server
## threw the whole run away with "level 3 time 6.101 is below the floor of 8".
## The player saw their run save locally and never reach the board.
##
## A floor is only safe if it is below the fastest time physically possible, so
## this derives that bound from the levels themselves rather than trusting
## anyone's estimate:
##
##   * A level cannot be finished without touching every pickup in it, so the
##     cat must reach both the leftmost and the rightmost thing it has to visit.
##     Its horizontal travel is therefore at least the span between them.
##   * `_handle_acceleration()` moves `velocity.x` toward `input_axis * speed`
##     with `move_toward`, which does not overshoot, so `speed` -- 200 px/s --
##     is a hard cap and not an average.
##   * span / speed is thus a true lower bound on the level's duration. It
##     ignores jumping, climbing, backtracking and acceleration, all of which
##     only make a real run slower.
##
## The floors are then set below that bound with room to spare, because the
## bound models horizontal travel only and the cost of being slightly too low is
## nothing: a floor that is too generous misses a cheater, while one that is too
## tight silently deletes real runs and nobody finds out.

const LEVELS := [
	"res://levels/level_one.tscn",
	"res://levels/level_two.tscn",
	"res://levels/level_three.tscn",
	"res://levels/level_four.tscn",
	"res://levels/level_five.tscn",
]

## Mirrors `level_time_floors()` in
## supabase/migrations/0005_time_floors.sql. Keep the two equal -- the SQL is
## what binds, and this is the only thing that checks it is sane.
const FLOORS: Array[float] = [3.0, 2.5, 4.0, 1.5, 5.0]

## How much of the physical bound a floor is allowed to be. Well under 1.0 on
## purpose: see the note above on which way the error should fall.
const MAX_FRACTION_OF_BOUND := 0.8

var _failures: int = 0


func _ready() -> void:
	print("floors must sit below the straight-line bound for each level")
	print("")

	for index in LEVELS.size():
		_check_level(index, str(LEVELS[index]))

	print("")
	print("RESULT %s" % ("PASS" if _failures == 0 else "FAIL (%d)" % _failures))
	get_tree().quit(1 if _failures > 0 else 0)


func _check_level(index: int, path: String) -> void:
	var root: Node = (load(path) as PackedScene).instantiate()

	var cat: Node2D = root.get_node_or_null("Cat") as Node2D
	var pickups: Array[Collectible] = []
	_collect(root, pickups)

	if cat == null or pickups.is_empty():
		print("FAIL %-18s no cat or no pickups" % path.get_file())
		_failures += 1
		root.free()
		return

	var speed: float = _speed_of(cat)
	var min_x: float = cat.position.x
	var max_x: float = cat.position.x
	for item: Collectible in pickups:
		min_x = minf(min_x, item.position.x)
		max_x = maxf(max_x, item.position.x)

	var span: float = max_x - min_x
	var bound: float = span / speed
	var floor_value: float = FLOORS[index]
	var allowed: float = bound * MAX_FRACTION_OF_BOUND

	var mark: String = "ok  " if floor_value <= allowed else "FAIL"
	print("%s %-18s span %4d px / %d px/s = %5.2fs bound   floor %.1fs" % [
		mark, path.get_file(), span, speed, bound, floor_value])

	if floor_value > allowed:
		_failures += 1
		print("       a floor of %.1fs is above %.0f%% of the %.2fs bound;"
				% [floor_value, MAX_FRACTION_OF_BOUND * 100.0, bound])
		print("       a legitimate run can be rejected. Lower it here AND in")
		print("       supabase/migrations/0005_time_floors.sql, then redeploy.")

	root.free()


## The cat's top horizontal speed, read from the movement data it actually
## carries rather than from the resource file it is expected to carry.
func _speed_of(cat: Node2D) -> float:
	var data: Resource = cat.get("movement_data") as Resource
	if data == null:
		return 200.0
	return float(data.get("speed"))


func _collect(node: Node, out: Array[Collectible]) -> void:
	if node is Collectible:
		out.append(node as Collectible)
	for child: Node in node.get_children():
		_collect(child, out)
