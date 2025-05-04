extends CharacterBody2D


const SPEED = 100.0
const ACCELERATION = 550.0
const FRICTION = 950.0
const JUMP_VELOCITY = -250.0

@onready var animated_sprite_2d: AnimatedSprite2D = $AnimatedSprite2D


func _physics_process(delta: float) -> void:
	_apply_gravity(delta)

	_handle_jump()

	var input_axis := Input.get_axis("ui_left", "ui_right")
	_handle_acceleration(input_axis, delta)
	_apply_friction(input_axis, delta)

	_update_animation(input_axis)

	move_and_slide()


## Applies gravity to the player.
func _apply_gravity(delta) -> void:
	if not is_on_floor():
		velocity += get_gravity() * delta


## Handles the jumping mechanic for the player.
func _handle_jump() -> void:
	if is_on_floor():
		if Input.is_action_just_pressed("ui_accept"):
			velocity.y = JUMP_VELOCITY
	else:
		if (
			Input.is_action_just_released("ui_accept")
			and velocity.y < JUMP_VELOCITY / 2
		):
			velocity.y = JUMP_VELOCITY / 2


## Applies friction on the player's movement.
func _apply_friction(input_axis, delta) -> void:
	if input_axis == 0:
		velocity.x = move_toward(velocity.x, 0, FRICTION * delta)


## Gets the input direction and handle the movement/deceleration.
func _handle_acceleration(input_axis, delta) -> void:
	if input_axis != 0:
		velocity.x = move_toward(
				velocity.x,
				SPEED * input_axis,
				ACCELERATION * delta)


## Animate the player based on input.
func _update_animation(input_axis) -> void:
	if input_axis != 0:
		animated_sprite_2d.flip_h = (input_axis < 0)
		animated_sprite_2d.play("run")
	else:
		animated_sprite_2d.play("idle")

	if not is_on_floor():
		animated_sprite_2d.play("jump")
