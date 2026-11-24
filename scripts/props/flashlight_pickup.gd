extends Node3D

@export var pickup_range: float = 2.5
var _trigger_area: Area3D

func _ready() -> void:
	_trigger_area = Area3D.new()
	_trigger_area.collision_layer = 2
	_trigger_area.collision_mask = 0
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(0.4, 0.3, 0.5)
	shape.shape = box
	_trigger_area.add_child(shape)
	add_child(_trigger_area)


func _input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		var mouse_event := event as InputEventMouseButton
		if mouse_event.button_index == MOUSE_BUTTON_LEFT and mouse_event.pressed:
			if _is_looking_at_pickup():
				_give_to_player()
				get_viewport().set_input_as_handled()


func _is_looking_at_pickup() -> bool:
	var cam := get_viewport().get_camera_3d()
	if cam == null:
		return false
	var center := get_viewport().get_visible_rect().size * 0.5
	var from := cam.project_ray_origin(center)
	var to := from + cam.project_ray_normal(center) * pickup_range
	var query := PhysicsRayQueryParameters3D.create(from, to, 2)
	query.collide_with_areas = true
	query.collide_with_bodies = false
	var hit := get_world_3d().direct_space_state.intersect_ray(query)
	return not hit.is_empty() and hit["collider"] == _trigger_area


func _give_to_player() -> void:
	var player := get_tree().get_first_node_in_group("player")
	if player == null:
		player = get_tree().current_scene.find_child("Player", true, false)
	if player != null and player.has_method("collect_flashlight"):
		player.collect_flashlight()
		Captions.clear_task()
		var intro := get_tree().current_scene.find_child("IntroSequence", true, false)
		if intro:
			intro.on_flashlight_found()
		queue_free()
