extends "res://scripts/props/door.gd"


func interact() -> void:
	if not interactable:
		return
	var opening_by_player: bool = not toggle and _enemy_passage_waiters.is_empty()
	if opening_by_player:
		var sequence := get_tree().current_scene.find_child("BasementSequence", true, false)
		if is_instance_valid(sequence) and sequence.has_method(&"on_door3_opened"):
			sequence.call(&"on_door3_opened")
	await super.interact()


func can_player_interact(player: Node) -> bool:
	if not super.can_player_interact(player):
		return false

	var basement_sequence := get_tree().current_scene.find_child("BasementSequence", true, false)
	if basement_sequence != null \
		and basement_sequence.has_method(&"are_door3_tasks_complete") \
		and bool(basement_sequence.call(&"are_door3_tasks_complete")):
		return true

	Captions.show_caption(LOCKED_DOOR_MESSAGE, 2.0)
	return false
