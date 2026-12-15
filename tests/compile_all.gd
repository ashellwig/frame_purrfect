extends Node
## Load every script and scene in the project, which a plain startup sweep does
## not -- it only touches what the main scene reaches. That gap let a screen
## with a deleted function ship as "compiles clean".
func _ready() -> void:
	var bad := 0
	for dir in ["res://", "res://tests/", "res://tools/"]:
		var d := DirAccess.open(dir)
		if d == null:
			continue
		for f in d.get_files():
			if not (f.ends_with(".gd") or f.ends_with(".tscn")):
				continue
			var path: String = dir + f
			if path == "res://tests/compile_all.gd":
				continue
			if load(path) == null:
				print("FAIL load %s" % path)
				bad += 1
	print("RESULT %s" % ("PASS" if bad == 0 else "FAIL (%d)" % bad))
	get_tree().quit(1 if bad > 0 else 0)
