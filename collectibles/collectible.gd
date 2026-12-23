class_name Collectible
extends Area2D
## Shared behaviour for every pickup (fish, heart).
##
## Collecting does NOT free the node. Dying resets the level back to the start,
## so a collected pickup has to be able to come back -- otherwise you could
## gather three of four fish, die, and then finish the level by grabbing a
## single fish from the spawn point.
##
## `levels/world.gd` owns the counting and the restoring; this script only reports that
## it was touched.

## Every pickup joins this group so levels/world.gd can find them without caring which
## kind they are.
const GROUP := "Collectibles"

## Played on pickup. Set per scene: the fish cronches, the heart sparkles.
@export var pickup_sound: AudioStream
@export var pickup_volume_db: float = 0.0

## What the HUD counter calls these, plural and upper case. The counter used to
## read "FISH 2/3" on the two levels that collect hearts, which looks like the
## level is broken rather than the label.
@export var hud_name: String = "FISH"

var collected: bool = false


func _ready() -> void:
	add_to_group(GROUP)


## Mark as collected and hide it, keeping the node alive so it can come back.
func collect() -> void:
	if collected:
		return

	collected = true
	hide()
	Audio.play_sfx(pickup_sound, pickup_volume_db, 0.06)
	# Deferred: Godot will not let a body_entered handler flip monitoring during
	# the same physics flush.
	set_deferred("monitoring", false)
	Events.collectible_collected.emit()


## Put the pickup back, for when the player dies and the level resets.
func restore() -> void:
	if not collected:
		return

	collected = false
	show()
	set_deferred("monitoring", true)


func _on_body_entered(_body: Node2D) -> void:
	collect()
