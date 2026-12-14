extends CharacterBody2D


@export var movement_data: PlayerMovementData


@onready var animated_sprite_2d: AnimatedSprite2D = $AnimatedSprite2D
@onready var coyote_jump_timer: Timer = $CoyoteJumpTimer
@onready var starting_position: Vector2 = global_position


func _physics_process(delta: float) -> void:
	_apply_gravity(delta)

	_handle_jump()

	var input_axis: float = Input.get_axis("move_left", "move_right")
	_handle_acceleration(input_axis, delta)
	_apply_friction(input_axis, delta)
	_apply_air_resistance(input_axis, delta)

	var was_on_floor: bool = is_on_floor()
	move_and_slide()
	var just_left_ledge: bool = (
			was_on_floor
			and not is_on_floor()
			and velocity.y >= 0
	)
	if just_left_ledge:
		coyote_jump_timer.start()

	_update_animation(input_axis)


## Applies gravity to the player.
func _apply_gravity(delta: float) -> void:
	if not is_on_floor():
		velocity += get_gravity() * movement_data.gravity_scale * delta


## Handles the jumping mechanic for the player.
func _handle_jump() -> void:
	if is_on_floor() or coyote_jump_timer.time_left > 0.0:
		if Input.is_action_pressed("jump"):
			velocity.y = movement_data.jump_velocity
			coyote_jump_timer.stop()

	if not is_on_floor():
		if (
				Input.is_action_just_released("jump")
				and velocity.y < movement_data.jump_velocity / 2
		):
			velocity.y = movement_data.jump_velocity / 2


## Applies friction on the player's movement.
func _apply_friction(input_axis: float, delta: float) -> void:
	if input_axis == 0 and is_on_floor():
		velocity.x = move_toward(velocity.x, 0, movement_data.friction * delta)


## Adds air resistance to the player.
func _apply_air_resistance(input_axis: float, delta: float) -> void:
	if input_axis == 0 and not is_on_floor():
		velocity.x = move_toward(velocity.x,
				0,
				movement_data.air_resistance * delta)


## Gets the input direction and handle the movement/deceleration.
func _handle_acceleration(input_axis: float, delta: float) -> void:
	if input_axis != 0:
		velocity.x = move_toward(
				velocity.x,
				movement_data.speed * input_axis,
				movement_data.acceleration * delta)


## Animate the player based on input.
func _update_animation(input_axis: float) -> void:
	if input_axis != 0:
		animated_sprite_2d.flip_h = (input_axis < 0)

	if not is_on_floor():
		# Separate rising and falling frames so the player can read which way
		# they are travelling without waiting to see the arc.
		animated_sprite_2d.play("jump" if velocity.y < 0.0 else "fall")
	elif input_axis != 0:
		animated_sprite_2d.play("run")
	else:
		animated_sprite_2d.play("idle")


## Detects a player's collision with hazards.
func _on_hazard_detector_area_entered(_area: Area2D) -> void:
	global_position = starting_position
	velocity = Vector2.ZERO
	Events.player_died.emit()
