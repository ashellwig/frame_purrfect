extends Node
## Check the audio wiring: everything that can be wrong without being audible
## in a headless run.
##
## Run with:
##   /Applications/Godot.app/Contents/MacOS/Godot --headless --path . res://tests/audio_check.tscn
##
## Headless Godot uses a dummy audio driver, so nothing here listens to the
## sound itself -- that needs ears. What it does catch: a bus layout that did
## not load (every player would silently fall back to Master), music that does
## not loop (it would stop dead after half a minute), an effect that does loop
## (a meow forever), and a pickup or button that never got its sound.

var _passed: int = 0
var _failed: int = 0


func _check(label: String, actual: Variant, expected: Variant) -> void:
	if actual == expected:
		_passed += 1
		print("pass  %s -- %s" % [label, actual])
	else:
		_failed += 1
		print("FAIL  %s -- got %s, wanted %s" % [label, actual, expected])


## Is any effect voice currently playing `stream`?
func _sounding(stream: AudioStream) -> bool:
	for voice: AudioStreamPlayer in Audio._voices:
		if voice.stream == stream and voice.playing:
			return true
	return false


func _ready() -> void:
	_check("Music bus exists", AudioServer.get_bus_index(Audio.MUSIC_BUS) > 0, true)
	_check("SFX bus exists", AudioServer.get_bus_index(Audio.SFX_BUS) > 0, true)
	_check("music sits under the effects",
			AudioServer.get_bus_volume_db(AudioServer.get_bus_index(Audio.MUSIC_BUS))
			< AudioServer.get_bus_volume_db(AudioServer.get_bus_index(Audio.SFX_BUS)), true)

	for pair: Array in [["menu music", Audio.MENU_MUSIC], ["level music", Audio.LEVEL_MUSIC]]:
		var wav := pair[1] as AudioStreamWAV
		_check("%s loops" % pair[0], wav.loop_mode != AudioStreamWAV.LOOP_DISABLED, true)
		_check("%s is a real track" % pair[0], wav.get_length() > 15.0, true)

	for pair: Array in [["meow", Audio.MEOW], ["cronch", Audio.CRONCH], ["heart", Audio.HEART],
			["jump", Audio.JUMP], ["level complete", Audio.LEVEL_COMPLETE], ["click", Audio.CLICK]]:
		var wav := pair[1] as AudioStreamWAV
		_check("%s does not loop" % pair[0], wav.loop_mode, AudioStreamWAV.LOOP_DISABLED)
		_check("%s is short" % pair[0], wav.get_length() < 2.0, true)

	_check("jump is shorter than a jump", Audio.JUMP.get_length() < 0.2, true)

	for pair: Array in [["fish", "res://collectibles/fish.tscn", Audio.CRONCH],
			["heart", "res://collectibles/heart.tscn", Audio.HEART]]:
		var pickup: Collectible = (load(pair[1]) as PackedScene).instantiate()
		_check("%s plays its own sound" % pair[0], pickup.pickup_sound, pair[2])
		pickup.free()

	Audio.play_music(Audio.MENU_MUSIC)
	_check("menu music starts", Audio.current_music(), Audio.MENU_MUSIC)
	Audio.play_music(Audio.MENU_MUSIC)
	_check("asking again keeps the same track", Audio.current_music(), Audio.MENU_MUSIC)
	Audio.play_music(Audio.LEVEL_MUSIC)
	_check("a level switches track", Audio.current_music(), Audio.LEVEL_MUSIC)

	Events.player_died.emit()
	_check("a death meows", _sounding(Audio.MEOW), true)

	var fish: Collectible = (load("res://collectibles/fish.tscn") as PackedScene).instantiate()
	add_child(fish)
	fish.collect()
	_check("eating a fish cronches", _sounding(Audio.CRONCH), true)
	fish.queue_free()

	var button := Button.new()
	add_child(button)
	_check("a new button gets the click",
			button.pressed.is_connected(Audio._on_button_pressed), true)
	button.queue_free()

	print("%d passed, %d failed" % [_passed, _failed])
	print("RESULT %s" % ("PASS" if _failed == 0 else "FAIL"))
	get_tree().quit(1 if _failed > 0 else 0)
