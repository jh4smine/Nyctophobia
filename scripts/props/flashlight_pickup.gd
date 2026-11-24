extends Node3D

@export_range(1.0, 3.0, 0.1) var pickup_range: float = 1.8

const FLASHLIGHT_PICKUP_GROUP: StringName = &"flashlight_pickups"
const INTERACTION_COLLISION_LAYER: int = 4
const WORLD_COLLISION_LAYER: int = 1
const OUTLINE_SHADER: Shader = preload("res://player/flashlight_pickup_outline.gdshader")

var _trigger_area: Area3D
var _outline_material: ShaderMaterial
var _outline_meshes: Array[MeshInstance3D] = []
var _interaction_available: bool = false
var _outline_is_visible: bool = false
var _collected: bool = false

func _ready() -> void:
	add_to_group(FLASHLIGHT_PICKUP_GROUP)
	_create_interaction_area()
	_create_outline_meshes()


func _process(_delta: float) -> void:
	if _collected:
		return
	_interaction_available = _player_can_collect() and _is_looking_at_pickup()
	_set_outline_visible(_interaction_available)


func _input(event: InputEvent) -> void:
	if _collected or not _interaction_available or not event.is_action_pressed(&"interact"):
		return
	if event is InputEventKey and (event as InputEventKey).echo:
		return
	get_viewport().set_input_as_handled()


func is_interaction_available() -> bool:
	return _interaction_available and not _collected


func interact() -> void:
	if _collected or not _player_can_collect() or not _is_looking_at_pickup():
		return
	var player: Node = _get_player()
	if player == null or not player.has_method(&"collect_flashlight"):
		return

	_collected = true
	_interaction_available = false
	_set_outline_visible(false)
	player.call(&"collect_flashlight")
	Captions.clear_task()
	var intro: Node = get_tree().current_scene.find_child("IntroSequence", true, false)
	if intro != null and intro.has_method(&"on_flashlight_found"):
		intro.call(&"on_flashlight_found")
	queue_free()


func _create_interaction_area() -> void:
	_trigger_area = Area3D.new()
	_trigger_area.name = "FlashlightPickupArea"
	_trigger_area.collision_layer = INTERACTION_COLLISION_LAYER
	_trigger_area.collision_mask = 0
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(0.4, 0.3, 0.5)
	shape.shape = box
	_trigger_area.add_child(shape)
	add_child(_trigger_area)


func _create_outline_meshes() -> void:
	_outline_material = ShaderMaterial.new()
	_outline_material.shader = OUTLINE_SHADER
	_outline_material.set_shader_parameter(&"outline_color", Color.WHITE)
	_outline_material.set_shader_parameter(&"outline_thickness", 0.008)

	var source_meshes: Array[Node] = find_children("*", "MeshInstance3D", true, false)
	for source_node: Node in source_meshes:
		var source_mesh := source_node as MeshInstance3D
		if source_mesh == null or source_mesh.mesh == null or source_mesh.get_parent() == null:
			continue
		var outline_mesh := MeshInstance3D.new()
		outline_mesh.name = "%sOutline" % source_mesh.name
		outline_mesh.mesh = source_mesh.mesh
		outline_mesh.material_override = _outline_material
		outline_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		outline_mesh.layers = source_mesh.layers
		outline_mesh.transform = source_mesh.transform
		outline_mesh.visible = false
		source_mesh.get_parent().add_child(outline_mesh)
		_outline_meshes.append(outline_mesh)


func _is_looking_at_pickup() -> bool:
	var camera: Camera3D = get_viewport().get_camera_3d()
	if camera == null or _trigger_area == null:
		return false

	var center: Vector2 = get_viewport().get_visible_rect().size * 0.5
	var from: Vector3 = camera.project_ray_origin(center)
	var to: Vector3 = from + camera.project_ray_normal(center) * pickup_range
	var target_query := PhysicsRayQueryParameters3D.create(
		from,
		to,
		INTERACTION_COLLISION_LAYER
	)
	target_query.collide_with_areas = true
	target_query.collide_with_bodies = false
	var target_hit: Dictionary = get_world_3d().direct_space_state.intersect_ray(target_query)
	if target_hit.is_empty() or target_hit.get("collider") != _trigger_area:
		return false

	var target_position: Vector3 = target_hit.get("position", to)
	return _has_clear_line_of_sight(from, target_position)


func _has_clear_line_of_sight(from: Vector3, to: Vector3) -> bool:
	var excluded_rids: Array[RID] = []
	var player: Node = _get_player()
	if player is CollisionObject3D:
		excluded_rids.append((player as CollisionObject3D).get_rid())
	var blocker_query := PhysicsRayQueryParameters3D.create(
		from,
		to,
		WORLD_COLLISION_LAYER,
		excluded_rids
	)
	blocker_query.collide_with_areas = false
	blocker_query.collide_with_bodies = true
	return get_world_3d().direct_space_state.intersect_ray(blocker_query).is_empty()


func _player_can_collect() -> bool:
	var player: Node = _get_player()
	return (
		player != null
		and player.has_method(&"collect_flashlight")
		and not bool(player.get(&"has_flashlight"))
		and _containing_drawer_is_fully_open()
	)


func _containing_drawer_is_fully_open() -> bool:
	var drawer: Node = get_parent()
	return drawer != null \
		and drawer.has_method(&"is_fully_open") \
		and bool(drawer.call(&"is_fully_open"))


func _get_player() -> Node:
	var player: Node = get_tree().get_first_node_in_group(&"player")
	if player == null and get_tree().current_scene != null:
		player = get_tree().current_scene.find_child("Player", true, false)
	return player


func _set_outline_visible(should_be_visible: bool) -> void:
	if should_be_visible == _outline_is_visible:
		return
	_outline_is_visible = should_be_visible
	for outline_mesh: MeshInstance3D in _outline_meshes:
		if is_instance_valid(outline_mesh):
			outline_mesh.visible = should_be_visible
