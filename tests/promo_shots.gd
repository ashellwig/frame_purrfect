extends Node
## Captures promo screenshots for the website. Dev tool, not a test.
##
## Run with:
##   /Applications/Godot.app/Contents/MacOS/Godot --path . tests/promo_shots.tscn
##
## Writes PNGs to `user://promo_shots/`. The window is forced to an exact
## integer multiple of the 960x540 native viewport and every capture is halved
## with nearest-neighbour only (never resampled), so the pixel art stays crisp:
## a macOS HiDPI surface renders at 2x the window, which folds back exactly.
##
## Nothing here is persisted. The signed-in session and the real local
## leaderboard are left alone -- the account fields and the leaderboard entries
## are only overridden in memory, so a developer's own save is not clobbered and
## no real email address ends up in a public screenshot.

const OUT_DIR := "user://promo_shots"
const NATIVE := Vector2i(960, 540)
const SCALE := 2

## Stand-in runs for the leaderboard shot, held in memory only.
const PROMO_RUNS: Array = [
	["Ash", 182.41, 18],
	["Lily", 194.08, 18],
	["Ichigo", 211.73, 17],
	["Kojack", 240.56, 16],
	["Trinity", 263.19, 15],
]


## The coat the website should show. Pinned rather than inherited, because
## `Settings.coat` is a persisted developer preference: left to itself, whoever
## shot the promos last decided which cat the site advertises. Two consecutive
## shoots once produced a tabby and then a tortoiseshell, with no deliberate
## change in between -- a test run had moved the saved setting.
const PROMO_COAT := "orange_tabby"


func _ready() -> void:
	DirAccess.make_dir_recursive_absolute(OUT_DIR)
	get_window().size = NATIVE * SCALE
	_go_offline()
	_seed_leaderboard()

	var coat_before := Settings.coat
	Settings.coat = PROMO_COAT
	await get_tree().process_frame

	await _shoot_title()
	await _shoot_gameplay()
	await _shoot_leaderboard()

	# Give the developer's own choice back, exactly as the suites do.
	Settings.coat = coat_before

	print("done -- ", ProjectSettings.globalize_path(OUT_DIR))
	get_tree().quit()


## Present the signed-out state: no real address on a public screenshot, and no
## write back to `user://session.json`.
func _go_offline() -> void:
	Supabase._access_token = ""
	Supabase._refresh_token = ""
	Supabase._user_id = ""
	Supabase._email = ""
	Supabase._email_verified = false
	Supabase.pending_email = ""


func _seed_leaderboard() -> void:
	Leaderboard._entries.clear()
	for run: Array in PROMO_RUNS:
		Leaderboard._entries.append({
			"name": str(run[0]),
			"total_time": float(run[1]),
			"splits": [] as Array[float],
			"collectibles": int(run[2]),
			"date": "2026-12-14T00:00:00",
		})


func _shoot_title() -> void:
	var menu: Node = (load("res://ui/start_menu.tscn") as PackedScene).instantiate()
	get_tree().root.add_child(menu)
	await _settle(20)
	_capture("title")
	menu.queue_free()
	await get_tree().process_frame


## Where to stand the cat for the gameplay shot, in level-four world pixels.
##
## levels/world.gd now clamps the camera to the map, so the framing no longer depends
## only on the cat -- but the cat still decides which part of the map is on
## screen. (11, 14) is the ledge halfway up the staircase: a heart one tile
## left, a spike one tile right, and the rest of the climb above.
const SHOT_TILE := Vector2i(11, 14)

## Tiles are 32 px since the resolution doubled. A stale value here does not
## fail, it just stands the cat in the wrong place, which is harder to notice.
const TILE := 32


func _shoot_gameplay() -> void:
	# Level four: past the checkpoint, where the spike layout gets mean.
	var level: Node = (load("res://levels/level_four.tscn") as PackedScene).instantiate()
	get_tree().root.add_child(level)

	# levels/world.gd pauses the tree for a fade and a three-second countdown, and the
	# shot is not of a dimmed screen with "Start in 3" across it. Wait it out,
	# then force the state it ends in rather than trusting the timing.
	var waited: int = 0
	while waited < 300 and (get_tree().paused or level.start_in.visible):
		await get_tree().process_frame
		waited += 1
	print("countdown cleared after %d frames (paused=%s)" % [waited, get_tree().paused])
	level.get_node("AnimationPlayer").stop()
	level.start_in.visible = false
	get_tree().paused = false
	await _settle(10)

	# The cat's origin is at its feet, so this is the top of the tile below.
	var cat: Node2D = level.get_node("Cat")
	cat.global_position = Vector2(
			SHOT_TILE.x * TILE + TILE / 2.0,
			(SHOT_TILE.y + 1) * TILE
	)
	await _settle(20)
	_capture("gameplay_stand")

	# A standing cat is a dull advert. Jump straight up -- it lands back on the
	# same tile, so the shot never costs a death (dying here would bounce the
	# run to level three and tear down the scene mid-capture).
	Input.action_press("jump")
	await _settle(8)
	Input.action_release("jump")
	_capture("gameplay_jump")
	await _settle(6)
	_capture("gameplay_apex")

	level.queue_free()
	await get_tree().process_frame


func _shoot_leaderboard() -> void:
	var board: Node = (load("res://ui/leaderboard_screen.tscn") as PackedScene).instantiate()
	get_tree().root.add_child(board)
	await _settle(24)
	_capture("leaderboard")
	board.queue_free()
	await get_tree().process_frame


func _settle(frames: int) -> void:
	for _i in frames:
		await get_tree().process_frame


func _capture(shot_name: String) -> void:
	var image: Image = get_tree().root.get_texture().get_image()
	# Fold a HiDPI surface back down by exact halving. Nearest-neighbour picks
	# one pixel out of each identical 2x2 block, so this is lossless rather than
	# a resample -- anything smoother would turn 16 px tiles to mush.
	while image.get_width() > NATIVE.x * SCALE and image.get_width() % 2 == 0:
		image.resize(
				image.get_width() / 2,
				image.get_height() / 2,
				Image.INTERPOLATE_NEAREST
		)
	image.save_png("%s/%s.png" % [OUT_DIR, shot_name])
	print("shot %s (%dx%d)" % [shot_name, image.get_width(), image.get_height()])
