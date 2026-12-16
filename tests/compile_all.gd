extends Node
## Load every script and scene in the project, which a plain startup sweep does
## not -- it only touches what the main scene reaches. That gap let a screen
## with a deleted function ship as "compiles clean".
##
## Recursive, because the project is organised into feature folders: a scan of
## a fixed list of directories would pass without loading any of the game.
## `MIN_LOADED` is the guard against that -- a sweep that finds almost nothing
## is a broken sweep, not a clean one.

## Third-party and generated folders, which are not ours to compile.
const SKIP_DIRS := ["addons", ".godot", ".git", "build"]

## Comfortably under the real count, so ordinary deletions do not trip it, but
## far above what a sweep that lost its way would find.
const MIN_LOADED := 50


func _ready() -> void:
	var stats := {"loaded": 0, "bad": 0}
	_scan("res://", stats)
	var loaded: int = stats["loaded"]
	var bad: int = stats["bad"]
	print("loaded %d scripts and scenes" % loaded)
	if loaded < MIN_LOADED:
		print("FAIL only %d files found, expected at least %d" % [loaded, MIN_LOADED])
		bad += 1
	print("RESULT %s" % ("PASS" if bad == 0 else "FAIL (%d)" % bad))
	get_tree().quit(1 if bad > 0 else 0)


func _scan(dir: String, stats: Dictionary) -> void:
	var d := DirAccess.open(dir)
	if d == null:
		return
	for sub in d.get_directories():
		if sub in SKIP_DIRS:
			continue
		_scan(dir.path_join(sub), stats)
	for f in d.get_files():
		if not (f.ends_with(".gd") or f.ends_with(".tscn")):
			continue
		var path := dir.path_join(f)
		if path == "res://tests/compile_all.gd":
			continue
		if load(path) == null:
			print("FAIL load %s" % path)
			stats["bad"] += 1
		else:
			stats["loaded"] += 1
