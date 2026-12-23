extends Node
## Check what the HUD's two running numbers mean.
##
## Run with:
##   /Applications/Godot.app/Contents/MacOS/Godot --headless --path . tests/run_state_check.tscn
##
## Both numbers used to mean something other than what they looked like:
##
## - The clock was the current level's split, so it reset to zero at every
##   level boundary and the run's real total only showed up on the completion
##   screen. It now shows banked splits plus progress through this level.
## - "RUN n" was a running total of pickups, so it fell back down whenever a
##   death handed a level's pickups in. It is the attempt number: it moves on
##   Start Game and on nothing else.
##
## The attempt number is also stored, so this suite touches
## `user://settings.json`. It puts the count back where it found it on the way
## out -- a test should not inflate the player's own tally.

var _passed: int = 0
var _failed: int = 0
var _restore_attempts: int = 0


func _ready() -> void:
	_restore_attempts = Settings.attempts

	_attempts_advance_only_on_start()
	_deaths_do_not_advance_the_attempt()
	_attempts_survive_a_reload()
	_time_totals_the_run()

	# Leave the player's own count as we found it.
	Settings.attempts = _restore_attempts
	Settings._save()

	print("%d passed, %d failed" % [_passed, _failed])
	print("RESULT %s" % ("PASS" if _failed == 0 else "FAIL"))
	get_tree().quit(1 if _failed > 0 else 0)


func _attempts_advance_only_on_start() -> void:
	Settings.attempts = 0

	RunState.begin_run()
	_check("first Start Game is run 1", RunState.run_number, 1)

	RunState.begin_run()
	_check("the next Start Game is run 2", RunState.run_number, 2)
	_check("the stored count agrees", Settings.attempts, 2)


## The example that defines the rule: start, die, reach level four, die again,
## and it is still the same run.
func _deaths_do_not_advance_the_attempt() -> void:
	Settings.attempts = 0
	RunState.begin_run()

	# A death that respawns in place changes no run state at all, and a
	# checkpoint bounce back to level three trims the splits past it. Neither
	# touches the attempt number.
	RunState.finish_level(30.0, 3)
	RunState.finish_level(30.0, 3)
	RunState.finish_level(30.0, 4)
	RunState.rewind_to(2)

	_check("still run 1 after dying back to the checkpoint",
			RunState.run_number, 1)
	_check("and the splits past the checkpoint are gone",
			RunState.level_times.size(), 2)
	_check("while the attempt count has not moved", Settings.attempts, 1)


func _attempts_survive_a_reload() -> void:
	Settings.attempts = 41
	Settings._save()

	# Forget it, then read the file back the way a fresh launch would.
	Settings.attempts = 0
	Settings._load()
	_check("the count is read back after a restart", Settings.attempts, 41)

	RunState.begin_run()
	_check("and the next run carries on from it", RunState.run_number, 42)


## The clock the HUD shows is the whole run, not the level.
func _time_totals_the_run() -> void:
	RunState.begin_run()
	_check("a fresh run starts at zero", RunState.total_time(), 0.0)

	RunState.finish_level(31.5, 3)
	RunState.finish_level(28.5, 3)
	_check("banked splits add up", RunState.total_time(), 60.0)

	# What world.gd::_process() puts on screen: everything banked, plus however
	# far into the current level you are.
	var into_this_level: float = 12.25
	_check("the HUD clock counts on from the banked total",
			RunState.format_time(RunState.total_time() + into_this_level),
			"1:12.25")

	# The same seconds through the old per-level clock, for contrast: this is
	# what the player saw on level three of a two-minute run.
	_check("a per-level clock would have shown only this",
			RunState.format_time(into_this_level), "12.25s")


func _check(label: String, got: Variant, want: Variant) -> void:
	if got == want:
		_passed += 1
		print("pass  %s -- %s" % [label, got])
		return
	_failed += 1
	print("FAIL  %s -- got %s, wanted %s" % [label, got, want])
