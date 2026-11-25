extends StaticBody3D

@export var lore_texture: Texture2D
@export var lore_viewer_path: NodePath
@export_range(0.8, 3.0, 0.05) var interaction_range: float = 1.6
@export_multiline var caption_text: String = "A crayon drawing I made when I was seven. Why did I scratch out his face?"
@onready var _lore_viewer: Node = get_node_or_null(lore_viewer_path)
@onready var _area: Area3D = get_node_or_null("Area3D")


func _input(event: InputEvent) -> void:
	if _lore_viewer != null and _lore_viewer.get("is_open"):
		return
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and event.pressed:
		if _is_targeted():
			open_lore()
			get_viewport().set_input_as_handled()


func open_lore() -> void:
	if _lore_viewer != null and lore_texture != null and _lore_viewer.has_method("open_lore"):
		_lore_viewer.call("open_lore", lore_texture, caption_text)


func _is_targeted() -> bool:
	var cam := get_viewport().get_camera_3d()
	if cam == null or _area == null:
		return false
	var center := get_viewport().get_visible_rect().size * 0.5
	var from := cam.project_ray_origin(center)
	var to := from + cam.project_ray_normal(center) * interaction_range

	var query := PhysicsRayQueryParameters3D.create(from, to, 2)
	query.collide_with_areas = true
	query.collide_with_bodies = false
	var hit := get_world_3d().direct_space_state.intersect_ray(query)
	if hit.is_empty() or hit.get("collider") != _area:
		return false

	var excluded: Array[RID] = [get_rid()]
	var player := get_tree().get_first_node_in_group(&"player")
	if player == null and get_tree().current_scene != null:
		player = get_tree().current_scene.find_child("Player", true, false)
	if player is CollisionObject3D:
		excluded.append((player as CollisionObject3D).get_rid())
	var ancestor: Node = get_parent()
	while ancestor != null:
		if ancestor is CollisionObject3D:
			excluded.append((ancestor as CollisionObject3D).get_rid())
		ancestor = ancestor.get_parent()

	var blocker := PhysicsRayQueryParameters3D.create(from, hit.get("position", to), 1, excluded)
	blocker.collide_with_areas = false
	blocker.collide_with_bodies = true
	return get_world_3d().direct_space_state.intersect_ray(blocker).is_empty()
