extends Area2D


## Collect the fish on collision with the cat's body.
func _on_body_entered(_body: Node2D) -> void:
	queue_free()

	var fish: Array[Node] = get_tree().get_nodes_in_group("Fish")

	if fish.size() == 1:
		Events.level_completed.emit.call_deferred()
