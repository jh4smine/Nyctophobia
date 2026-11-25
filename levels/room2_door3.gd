extends "res://scripts/props/door.gd"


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
