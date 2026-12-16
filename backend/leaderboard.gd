extends Node
## Leaderboards for full playthroughs, ranked by total time.
##
## Autoloaded as `Leaderboard`. There are two boards and they serve different
## purposes:
##
## - LOCAL lives in a JSON file under `user://`. It needs no account and no
##   network, so the game stays playable on a plane and a fresh install has
##   something to show immediately.
## - GLOBAL lives in Postgres and needs a signed-in account. The client cannot
##   write it directly: submissions go through the `submit_run` function, which
##   validates them server-side (see supabase/migrations/0001_leaderboard.sql).
##
## Both are normalised to the same entry shape -- {name, total_time, splits,
## collectibles, date} -- so the leaderboard screen draws either with one code
## path.

const SAVE_PATH := "user://leaderboard.json"
const SCHEMA_VERSION := 1

## Beyond this the local list is trimmed; nobody scrolls past twenty.
const MAX_ENTRIES := 20

const MAX_NAME_LENGTH := 12

enum Source {
	LOCAL,
	GLOBAL,
}

## Rank of the entry submitted this session, so the screen can highlight it.
## Tracked per board, since a run can place differently on each.
var last_rank: int = -1
var last_global_rank: int = -1

var _entries: Array[Dictionary] = []
var _global: Array[Dictionary] = []
var _global_loaded: bool = false


func _ready() -> void:
	_load()


## Entries for a board, fastest first.
##
## GLOBAL returns whatever the last `refresh_global()` fetched, so call that
## first; it does not fetch on demand, because the screen needs to be able to
## show a spinner and an error state around the request.
func entries(source: Source = Source.LOCAL) -> Array[Dictionary]:
	if source == Source.GLOBAL:
		return _global.duplicate(true)
	return _entries.duplicate(true)


## Whether the global board has been fetched at least once this session.
func global_loaded() -> bool:
	return _global_loaded


## Fetch the global board. Returns "" on success, else a message to show.
func refresh_global() -> String:
	if not Supabase.is_signed_in():
		return "sign in to see the global board"

	var result: Dictionary = await Supabase.select_rows(
			"runs?select=display_name,total_time,collectibles,best_set_at"
			+ "&order=total_time.asc&limit=%d" % MAX_ENTRIES)
	if not result["ok"]:
		return str(result["error"])

	var rows: Variant = result["data"]
	if not rows is Array:
		return "the server sent something unexpected"

	_global.clear()
	for row: Variant in rows as Array:
		if not row is Dictionary:
			continue
		var entry: Dictionary = row
		_global.append({
			"name": sanitize_name(str(entry.get("display_name", ""))),
			"total_time": float(entry.get("total_time", 0.0)),
			# The server does not send splits back: the board only needs totals,
			# and sending every split for twenty runs is wasted bandwidth.
			"splits": [] as Array[float],
			"collectibles": int(entry.get("collectibles", 0)),
			"date": str(entry.get("best_set_at", "")),
		})
	_global_loaded = true
	return ""


## Record a finished run.
##
## Always stored locally, so a run is never lost to a dropped connection, and
## submitted globally too when signed in. Returns
## {local_rank: int, global_rank: int, error: String}, where `global_rank` is -1
## if the run did not reach the server and `error` explains why.
func submit(player_name: String, total_time: float, splits: Array[float],
		collectibles: int) -> Dictionary:
	var clean := sanitize_name(player_name)
	var entry := {
		"name": clean,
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

	last_global_rank = -1
	if not Supabase.is_signed_in():
		return {
			"local_rank": last_rank,
			"global_rank": -1,
			"error": "not signed in -- saved on this machine only",
		}

	var result: Dictionary = await Supabase.call_function("submit_run", {
		"p_name": clean,
		"p_total": total_time,
		"p_splits": splits,
		"p_collectibles": collectibles,
	})
	if not result["ok"]:
		return {
			"local_rank": last_rank,
			"global_rank": -1,
			"error": str(result["error"]),
		}

	# A single-value function comes back as a bare JSON number, which parses as
	# a float -- rank 1 arrives as 1.0.
	last_global_rank = int(result["data"]) if result["data"] != null else -1
	# The board on screen is now stale; drop it so the next view refetches.
	_global_loaded = false
	return {"local_rank": last_rank, "global_rank": last_global_rank, "error": ""}


## Would this time make the local board? Used to decide whether to bother asking.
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
