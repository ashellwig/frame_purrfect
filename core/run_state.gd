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

## Seconds of play since Start Game, deaths and retries included.
##
## This is the run's actual length and what the leaderboard ranks. It is
## advanced by `levels/world.gd::_process()` and cleared by `begin_run()` and
## nothing else -- not by dying, not by a checkpoint bounce back to level
## three, not by Retry. A run you spent four minutes on took four minutes,
## however many of them the cat spent on spikes.
##
## It used to be the sum of `level_times`, which quietly excluded every failed
## attempt: dying on level five and bouncing to three dropped three splits and
## the clock fell backwards on screen.
##
## Accumulated from `delta` rather than read off the wall clock, so the time
## the tree spends paused -- the countdown, the pause menu, the level-complete
## screen -- is free, as it always was.
var run_seconds: float = 0.0

## Seconds taken per completed level, in play order.
##
## A breakdown of the attempts that worked, so these sum to *less* than
## `run_seconds` on any run that cost a death. The server knows: see the note on
## the total in supabase/migrations/0005_time_floors.sql.
var level_times: Array[float] = []

## Collectibles picked up per completed level, in play order.
var level_collectibles: Array[int] = []

## Name the player last submitted, reused to prefill the next prompt.
var player_name: String = ""

## Which attempt this is -- the HUD's "RUN n". 0 until the first Start Game, so
## a level launched straight from the editor has no attempt behind it.
##
## Set from `Settings.attempts`, which is where it is stored and where the
## reasoning for keeping it lives. It is deliberately NOT cleared by
## `begin_run()`: the whole point is that it survives one.
var run_number: int = 0


## Clear everything but the remembered name, ready for a fresh run.
##
## This is the one place an attempt is counted. Deaths do not reach it -- a
## respawn restores the level and a checkpoint bounce changes scene, neither of
## which starts a new run -- so pressing Start Game is the only thing that
## advances "RUN n", which is exactly the rule.
func begin_run() -> void:
	run_seconds = 0.0
	level_times.clear()
	level_collectibles.clear()
	run_number = Settings.begin_attempt()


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


## How long this run has taken, deaths included. What the board ranks.
func total_time() -> float:
	return run_seconds


## Sum of the completed levels' splits, which is less than `total_time()` by
## whatever the deaths cost. Used to show the difference, and by the test that
## checks the two still relate the way the server expects.
func splits_total() -> float:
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
