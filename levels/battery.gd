extends Area3D

@export var is_task_battery := false

func _ready() -> void:
	add_to_group("battery_pickups")
	tree_exiting.connect(_on_tree_exiting)

func _on_tree_exiting() -> void:
	if not is_task_battery:
		return
	var tree := get_tree()
	if tree == null or tree.current_scene == null:
		return
	var seq := tree.current_scene.find_child("BasementSequence", true, false)
	if seq and seq.has_method("on_battery_found"):
		seq.on_battery_found()
