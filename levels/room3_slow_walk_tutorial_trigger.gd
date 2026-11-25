extends Area3D

const PLAYER_GROUP: StringName = &"player"

var _tutorial_latched: bool = false


func _ready() -> void:
	body_entered.connect(_on_body_entered)


func _on_body_entered(body: Node3D) -> void:
	if _tutorial_latched or not body.is_in_group(PLAYER_GROUP):
		return
	var sequence := get_tree().current_scene.find_child("BasementSequence", true, false)
	if (
		not is_instance_valid(sequence)
		or not sequence.has_method(&"are_door3_tasks_complete")
		or not bool(sequence.call(&"are_door3_tasks_complete"))
	):
		return
	var tutorial := body.get_node_or_null("FirstChaseSprintTutorial")
	if not is_instance_valid(tutorial) or not tutorial.has_method(&"activate_slow_walk_tutorial"):
		return
	_tutorial_latched = true
	tutorial.call(&"activate_slow_walk_tutorial")
