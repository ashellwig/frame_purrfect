extends Node
## Count the pickups actually placed in the levels, and check the total against
## the number the leaderboard validates.
##
## Run with:
##   /Applications/Godot.app/Contents/MacOS/Godot --headless --path . tests/collectible_count.tscn
##
## Why this test exists. `submit_run()` on the server rejects any run whose
## collectible count is not exactly the total a full playthrough collects --
## that is the check which catches a forged payload, since a level cannot be
## finished without every pickup in it. The number has to be written down on the
## server, where nothing can see the scenes.
##
## It was written down as 11, and then the levels were widened to fill the
## 960x540 viewport and gained pickups. From that point every real playthrough
## reported 18 and was refused by the server with "a complete run collects 11
## fish, got 18" -- the run saved locally and never reached the global board.
## Nothing failed; the game just quietly stopped having a global leaderboard.
##
## So: count the pickups, compare against `RunState.RUN_COLLECTIBLES`, and leave
## a failure that names the SQL function to redeploy.

const LEVELS := [
	"res://levels/level_one.tscn",
	"res://levels/level_two.tscn",
	"res://levels/level_three.tscn",
	"res://levels/level_four.tscn",
	"res://levels/level_five.tscn",
]

var _failures: int = 0


func _ready() -> void:
	var total: int = 0
	for path: String in LEVELS:
		total += _count_level(path)

	print("")
	_check("pickups in a complete run", total, RunState.RUN_COLLECTIBLES)
	if total != RunState.RUN_COLLECTIBLES:
		print("       RunState.RUN_COLLECTIBLES and run_collectible_total() in")
		print("       supabase/migrations/0003_collectible_total.sql must both say %d," % total)
		print("       and the function has to be redeployed, or the server will")
		print("       reject every finished run.")

	print("RESULT %s" % ("PASS" if _failures == 0 else "FAIL (%d)" % _failures))
	get_tree().quit(1 if _failures > 0 else 0)


## Pickups in one level, reported per level so a failure says which one moved.
func _count_level(path: String) -> int:
	var root: Node = (load(path) as PackedScene).instantiate()
	var found: Array[Collectible] = []
	# Walking the tree rather than reading the Collectibles group: group
	# membership is added in Collectible._ready(), which does not run until the
	# node is inside the tree, and instancing five levels for real would start
	# their countdowns and their music.
	_collect(root, found)

	var nouns := {}
	for item: Collectible in found:
		nouns[item.hud_name] = true

	print("ok   %-22s %2d  %s" % [
		path.get_file(), found.size(), ", ".join(nouns.keys())])

	if found.is_empty():
		# A level with no pickups can never emit level_completed, because that
		# only fires when the last one is picked up.
		print("FAIL %s has no pickups, so it cannot be completed" % path.get_file())
		_failures += 1

	root.free()
	return found.size()


func _check(label: String, got: int, want: int) -> void:
	if got == want:
		print("ok   %s: %d" % [label, got])
		return
	print("FAIL %s: counted %d, RunState.RUN_COLLECTIBLES says %d" % [label, got, want])
	_failures += 1


func _collect(node: Node, out: Array[Collectible]) -> void:
	if node is Collectible:
		out.append(node as Collectible)
	for child: Node in node.get_children():
		_collect(child, out)
