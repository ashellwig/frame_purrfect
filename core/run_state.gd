extends Node
## Tracks the current playthrough: per-level times and pickups collected.
##
## Autoloaded as `RunState`. Reset at the start of a run, appended to as each
## level is completed, and read by the completion screen when it writes a
## leaderboard entry.


## Pickups a complete playthrough collects: fish on levels one, three and five
## (3 + 4 + 4), hearts on two and four (3 + 4).
##
## A level cannot be finished without every pickup in it, so this is a constant
## for a full run, which is why the server validates against it -- see
## `run_collectible_total()` in supabase/migrations/0003_collectible_total.sql.
## The two numbers are the same fact on either side of the network and nothing
## links them automatically, so `tests/collectible_count.gd` counts what the
## levels actually contain and fails if this drifts. Change a level's pickups
## and you must change this, the SQL function, and redeploy the function --
## otherwise the server rejects every finished run.
const RUN_COLLECTIBLES := 18

## Seconds taken per completed level, in play order.
var level_times: Array[float] = []

## Collectibles picked up per completed level, in play order.
var level_collectibles: Array[int] = []

## Name the player last submitted, reused to prefill the next prompt.
var player_name: String = ""


## Clear everything but the remembered name, ready for a fresh run.
func begin_run() -> void:
	level_times.clear()
	level_collectibles.clear()


## Record a finished level.
func finish_level(seconds: float, collectibles: int) -> void:
	level_times.append(seconds)
	level_collectibles.append(collectibles)


## Drop every split past the first `count` levels.
##
## Each level calls this on load with its own position, which makes the run
## self-correcting: replaying level three, however you got there, discards the
## splits for three and anything after it.
func rewind_to(count: int) -> void:
	var keep: int = maxi(count, 0)
	if level_times.size() > keep:
		level_times.resize(keep)
	if level_collectibles.size() > keep:
		level_collectibles.resize(keep)


## Total seconds across every level completed so far.
func total_time() -> float:
	var total: float = 0.0
	for seconds in level_times:
		total += seconds
	return total


## Total collectibles picked up across the run so far.
func total_collectibles() -> int:
	var total: int = 0
	for count in level_collectibles:
		total += count
	return total


## Format seconds the way the HUD and the leaderboard both show it.
func format_time(seconds: float) -> String:
	@warning_ignore("integer_division")
	var minutes: int = int(seconds) / 60
	var rest: float = seconds - float(minutes * 60)
	if minutes > 0:
		return "%d:%05.2f" % [minutes, rest]
	return "%.2fs" % rest
