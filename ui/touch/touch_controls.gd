extends CanvasLayer
## On-screen Left/Right/Jump/Pause buttons for touchscreens.
##
## Each `TouchScreenButton` below carries its own `action` ("move_left",
## "move_right", "jump", "pause"), so Godot drives `Input` directly on
## press/release. `player.gd` reads `Input.is_action_pressed()` / `get_axis()`
## exactly as it does for the keyboard, and `pause_screen.gd` reacts to the
## "pause" action the same way it reacts to Escape -- neither needed to change
## at all, and nothing here calls `Input.action_press()` by hand.
##
## PauseButton only has to get a player *into* the pause screen: once there,
## pause_screen.tscn's own Resume/Main Menu buttons are plain `Control`s, not
## `TouchScreenButton`s, so they are already touchable without anything here,
## pause or not.
##
## `TouchScreenButton` is a `Node2D`, not a `Button`, so it is invisible to
## `Audio`'s "every `BaseButton` clicks" auto-wiring. That matters here: a
## movement button is held, not tapped once, and a click on every press would
## be a click on every frame-perfect jump.
##
## Hidden whenever the tree is paused -- the countdown, the pause menu, the
## level-complete screen -- so a button held going into one of those cannot
## keep walking the cat, and the buttons do not float visibly on top of a
## screen they no longer affect. This script runs `process_mode = ALWAYS`
## specifically so that check keeps running while paused; see `pause_screen.gd`
## for the same technique with the same reason.

## True on an iOS/Android export, or any desktop with a touchscreen attached
## (a touch-capable dev machine, or an on-device debug build).
static func wanted() -> bool:
	return OS.has_feature("mobile") or DisplayServer.is_touchscreen_available()


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	visible = wanted()


func _process(_delta: float) -> void:
	visible = wanted() and not get_tree().paused
