extends Node
## Player preferences that are not part of a run.
##
## Autoloaded as `Settings`. Stored locally in `user://settings.json` rather
## than on the account, because the game is fully playable signed out and a
## cosmetic choice should not need a network round trip -- or an account at all.
## Following the coat across machines would need a `profiles` table alongside
## `runs`; this is the seam to replace if that becomes worth doing.

signal coat_changed(coat: String)

const SAVE_PATH := "user://settings.json"

## Keep in step with the sheets `tools/draw_cat.py` writes, and with the keys in
## `tools/coats.py`.
const COATS: Array[String] = ["orange_tabby", "tortoiseshell"]

const COAT_LABELS := {
	"orange_tabby": "Orange Tabby",
	"tortoiseshell": "Tortoiseshell",
}

var coat: String = "orange_tabby":
	set(value):
		var clean := value if COATS.has(value) else COATS[0]
		if clean == coat:
			return
		coat = clean
		_save()
		coat_changed.emit(coat)


func _ready() -> void:
	_load()


## Path to the sprite sheet for the current coat.
func coat_sheet_path() -> String:
	return "res://actors/cat/cat_sprite_%s.png" % coat


func coat_label() -> String:
	return str(COAT_LABELS.get(coat, coat))


func _save() -> void:
	var file := FileAccess.open(SAVE_PATH, FileAccess.WRITE)
	if file == null:
		push_warning("Settings: could not write %s" % SAVE_PATH)
		return
	file.store_string(JSON.stringify({"coat": coat}, "\t"))


func _load() -> void:
	if not FileAccess.file_exists(SAVE_PATH):
		return
	var file := FileAccess.open(SAVE_PATH, FileAccess.READ)
	if file == null:
		return
	# A hand-edited or truncated file should fall back to the default coat
	# rather than taking the game down.
	var parsed: Variant = JSON.parse_string(file.get_as_text())
	if not parsed is Dictionary:
		push_warning("Settings: %s is not valid JSON, using defaults" % SAVE_PATH)
		return
	var stored := str((parsed as Dictionary).get("coat", ""))
	# This runs through the setter, which re-saves and emits coat_changed. Both
	# are harmless during _ready: the file is rewritten with what it already
	# said, and nothing has connected to the signal yet.
	coat = stored if COATS.has(stored) else COATS[0]
