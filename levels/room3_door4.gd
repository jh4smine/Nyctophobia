extends "res://scripts/props/door.gd"


func interact() -> void:
	if not interactable:
		return
	var opening_by_player: bool = not toggle and _enemy_passage_waiters.is_empty()
	if opening_by_player:
		var sequence := get_tree().get_first_node_in_group(&"room4_sequence")
		if is_instance_valid(sequence) and sequence.has_method(&"on_door4_opened"):
			sequence.call(&"on_door4_opened")
	await super.interact()
