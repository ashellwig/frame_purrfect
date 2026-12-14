extends Node
## Local leaderboard, ranked by total time for a full playthrough.
##
## Autoloaded as `Leaderboard`. Entries live in a JSON file under `user://`,
## which is per-machine -- there is no account behind it yet. When sign-in via
## Google/Apple/Facebook arrives, this is the seam to replace: keep `entries()`
## and `submit()` and swap the file for a request. `SCHEMA_VERSION` is stored so
## a future migration can tell old local files apart.

const SAVE_PATH := "user://leaderboard.json"
const SCHEMA_VERSION := 1

## Beyond this the list is trimmed; nobody scrolls past twenty.
const MAX_ENTRIES := 20

const MAX_NAME_LENGTH := 12

## Rank of the entry submitted this session, so the screen can highlight it.
var last_rank: int = -1

var _entries: Array[Dictionary] = []


func _ready() -> void:
	_load()


## Entries, fastest first. Each is {name, total_time, splits, collectibles, date}.
func entries() -> Array[Dictionary]:
	return _entries.duplicate(true)


## Record a finished run. Returns the entry's 1-based rank.
func submit(player_name: String, total_time: float, splits: Array[float],
		collectibles: int) -> int:
	var entry := {
		"name": sanitize_name(player_name),
		"total_time": total_time,
		"splits": splits.duplicate(),
		"collectibles": collectibles,
		"date": Time.get_datetime_string_from_system(true),
	}
	_entries.append(entry)
	_sort()
	if _entries.size() > MAX_ENTRIES:
		_entries.resize(MAX_ENTRIES)
	_save()
	last_rank = _entries.find(entry) + 1
	return last_rank


## Would this time make the board? Used to decide whether to bother asking.
func would_place(total_time: float) -> bool:
	if _entries.size() < MAX_ENTRIES:
		return true
	return total_time < float(_entries[-1].get("total_time", INF))


## Trim a submitted name to something safe to store and draw.
static func sanitize_name(raw: String) -> String:
	var clean := raw.strip_edges()
	# Control characters and newlines would break the single-line layout.
	var out := ""
	for character in clean:
		if character.unicode_at(0) >= 32:
			out += character
	if out.is_empty():
		out = "Anonymous"
	return out.substr(0, MAX_NAME_LENGTH)


func clear() -> void:
	_entries.clear()
	_save()


func _sort() -> void:
	_entries.sort_custom(
			func(a: Dictionary, b: Dictionary) -> bool:
				return float(a.get("total_time", INF)) < float(b.get("total_time", INF))
	)


func _save() -> void:
	var file := FileAccess.open(SAVE_PATH, FileAccess.WRITE)
	if file == null:
		push_warning("Leaderboard: could not write %s (%s)" % [
				SAVE_PATH, error_string(FileAccess.get_open_error())])
		return
	file.store_string(JSON.stringify({
		"version": SCHEMA_VERSION,
		"entries": _entries,
	}, "\t"))


func _load() -> void:
	_entries.clear()
	if not FileAccess.file_exists(SAVE_PATH):
		return

	var file := FileAccess.open(SAVE_PATH, FileAccess.READ)
	if file == null:
		push_warning("Leaderboard: could not read %s" % SAVE_PATH)
		return

	# A hand-edited or truncated save should not take the game down with it.
	var parsed: Variant = JSON.parse_string(file.get_as_text())
	if not parsed is Dictionary:
		push_warning("Leaderboard: %s is not valid JSON, starting empty" % SAVE_PATH)
		return

	var raw: Variant = (parsed as Dictionary).get("entries", [])
	if not raw is Array:
		return

	for item: Variant in raw:
		if not item is Dictionary:
			continue
		var entry: Dictionary = item
		if not entry.has("name") or not entry.has("total_time"):
			continue
		var splits: Array[float] = []
		for value: Variant in entry.get("splits", []):
			splits.append(float(value))
		_entries.append({
			"name": sanitize_name(str(entry["name"])),
			"total_time": float(entry["total_time"]),
			"splits": splits,
			"collectibles": int(entry.get("collectibles", 0)),
			"date": str(entry.get("date", "")),
		})
	_sort()
