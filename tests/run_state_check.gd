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
	_music_can_be_muted()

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


## The clock is the whole run, and dying does not wind it back.
func _time_totals_the_run() -> void:
	RunState.begin_run()
	_check("a fresh run starts at zero", RunState.total_time(), 0.0)

	# world.gd::_process() does this every frame while the tree is not paused.
	RunState.run_seconds += 31.5
	RunState.finish_level(31.5, 3)
	RunState.run_seconds += 28.5
	RunState.finish_level(28.5, 3)
	_check("the clock is the run so far", RunState.total_time(), 60.0)
	_check("and matches the splits while nothing has gone wrong",
			RunState.splits_total(), 60.0)

	# Now die on level three and bounce back to it: the two splits past the
	# checkpoint go, the seconds spent earning them do not.
	RunState.run_seconds += 40.0
	RunState.finish_level(40.0, 4)
	RunState.run_seconds += 18.0
	RunState.rewind_to(2)

	_check("dying drops the split", RunState.level_times.size(), 2)
	_check("but the clock keeps every second of it",
			RunState.total_time(), 118.0)
	_check("so the splits now add up to less",
			RunState.splits_total(), 60.0)
	_check("and the difference is what the deaths cost",
			RunState.total_time() - RunState.splits_total(), 58.0)

	# The bug this replaced: the clock was the split sum, so this bounce made
	# the number on screen jump backwards from 1:40 to 1:00.
	_check("the old clock would have fallen back to this",
			RunState.format_time(RunState.splits_total()), "1:00.00")
	_check("while the HUD now reads", RunState.format_time(RunState.total_time()),
			"1:58.00")

	# Only Start Game resets it.
	RunState.begin_run()
	_check("a new run starts the clock over", RunState.total_time(), 0.0)


## Muting silences the Music bus and nothing else, and it is remembered.
func _music_can_be_muted() -> void:
	var was_muted: bool = Settings.music_muted
	var sfx: int = AudioServer.get_bus_index(Audio.SFX_BUS)

	Settings.music_muted = false
	_check("music plays by default", Audio.music_muted(), false)

	Settings.music_muted = true
	_check("muting silences the Music bus", Audio.music_muted(), true)
	# The meow is how you know you died; muting the music must not take it.
	_check("and leaves the SFX bus alone", AudioServer.is_bus_mute(sfx), false)

	# Persistence is checked against the file rather than by setting the value
	# back and forth: the setter saves, so assigning `false` to simulate a
	# restart would overwrite the very thing being tested.
	_check("muting is written to disk", _stored_music_muted(), true)

	# Reading it back leaves it set. `_load()` assigns the field directly rather
	# than through the setter -- that is what stops a load re-saving -- so it
	# emits nothing, and the bus is applied by `Audio._ready()` afterwards.
	# Autoload order makes that safe: project.godot lists Settings before Audio,
	# so the value is already there when Audio reads it.
	Settings._load()
	_check("and is still set after reading the file back",
			Settings.music_muted, true)
	Audio._apply_music_mute()
	_check("which Audio applies as it does at launch",
			Audio.music_muted(), true)

	Settings.music_muted = was_muted


## What `user://settings.json` currently says about the music.
func _stored_music_muted() -> Variant:
	if not FileAccess.file_exists(Settings.SAVE_PATH):
		return "no settings file"
	var file := FileAccess.open(Settings.SAVE_PATH, FileAccess.READ)
	if file == null:
		return "unreadable"
	var parsed: Variant = JSON.parse_string(file.get_as_text())
	if not parsed is Dictionary:
		return "not a dictionary"
	return (parsed as Dictionary).get("music_muted", "absent")


func _check(label: String, got: Variant, want: Variant) -> void:
	if got == want:
		_passed += 1
		print("pass  %s -- %s" % [label, got])
		return
	_failed += 1
	print("FAIL  %s -- got %s, wanted %s" % [label, got, want])
