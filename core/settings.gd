extends Node
## Player preferences that are not part of a run.
##
## Autoloaded as `Settings`. Stored locally in `user://settings.json` rather
## than on the account, because the game is fully playable signed out and a
## cosmetic choice should not need a network round trip -- or an account at all.
## Following the coat across machines would need a `profiles` table alongside
## `runs`; this is the seam to replace if that becomes worth doing.

signal coat_changed(coat: String)
signal music_muted_changed(muted: bool)

const SAVE_PATH := "user://settings.json"

## Keep in step with the sheets `tools/draw_cat.py` writes, and with the keys in
## `tools/coats.py`.
const COATS: Array[String] = ["orange_tabby", "tortoiseshell"]

const COAT_LABELS := {
	"orange_tabby": "Orange Tabby",
	"tortoiseshell": "Tortoiseshell",
}

## How many times **Start Game** has been pressed on this machine.
##
## The HUD's "RUN n" is this: which attempt you are on, not a score and nothing
## to do with pickups. Dying does not advance it -- a death is part of the
## attempt, and in a game built to kill you a counter that moved on every death
## would say nothing. Only starting again advances it.
##
## Stored rather than kept in memory, because the attempt count is the whole
## story in a game like this: "RUN 47" is worth something and a counter that
## went back to 1 every launch would not be. Zero until the first Start Game;
## the HUD shows at least 1 so a level opened straight from the editor still
## reads sensibly.
var attempts: int = 0

## Whether the music is silenced. Sound effects are unaffected: the cat's meow
## is a signal that you died, while the music is the part someone playing a
## level for the fortieth time stops wanting to hear.
##
## Applied by `Audio` to the Music bus rather than by stopping the player, so
## the track keeps its position and unmuting drops you back into it instead of
## restarting it from the top.
var music_muted: bool = false:
	set(value):
		if value == music_muted:
			return
		music_muted = value
		_save()
		music_muted_changed.emit(music_muted)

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


## Count a new attempt and return its number. Called by `RunState.begin_run()`.
func begin_attempt() -> int:
	attempts += 1
	_save()
	return attempts


func _save() -> void:
	var file := FileAccess.open(SAVE_PATH, FileAccess.WRITE)
	if file == null:
		push_warning("Settings: could not write %s" % SAVE_PATH)
		return
	file.store_string(JSON.stringify({
		"coat": coat,
		"attempts": attempts,
		"music_muted": music_muted,
	}, "\t"))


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
	# Before the coat, not after: setting the coat re-saves, and a save that ran
	# while these were still at their defaults would write the stored values
	# away. `music_muted` is assigned directly rather than through its setter for
	# the same reason -- the setter saves too, and nothing has connected to
	# `music_muted_changed` this early anyway.
	attempts = maxi(int((parsed as Dictionary).get("attempts", 0)), 0)
	music_muted = bool((parsed as Dictionary).get("music_muted", false))

	var stored := str((parsed as Dictionary).get("coat", ""))
	# This runs through the setter, which re-saves and emits coat_changed. Both
	# are harmless during _ready: the file is rewritten with what it already
	# said, and nothing has connected to the signal yet.
	coat = stored if COATS.has(stored) else COATS[0]
