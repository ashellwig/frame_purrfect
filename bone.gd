extends Area2D


## Collect the bones on collision with the shiba's body.
func _on_body_entered(_body: Node2D) -> void:
	queue_free()

	var bones: Array[Node] = get_tree().get_nodes_in_group("Bones")

	if bones.size() == 1:
		Events.level_completed.emit.call_deferred()
