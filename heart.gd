extends Area2D


## Collect the hearts on collision with the player's body.
func _on_body_entered(_body: Node2D) -> void:
	queue_free()
	var hearts: Array[Node] = get_tree().get_nodes_in_group("Hearts")

	if hearts.size() == 1:
		Events.level_completed.emit.call_deferred()
