extends Area3D

@export var pickup_prompt: String = "LEFT CLICK TO PICK UP SCREWDRIVER"
@export var collected_caption: String = "Found a screwdriver."
@export_range(0.5, 4.0, 0.1) var interaction_range: float = 2.5

const OUTLINE_SHADER: Shader = preload("res://player/flashlight_pickup_outline.gdshader")
const AIM_COLLISION_LAYER: int = 4

var _collected := false
var _aim_area: Area3D
var _outline_material: ShaderMaterial
var _outline_meshes: Array[MeshInstance3D] = []
var _outline_visible := false


func _ready() -> void:
	add_to_group(&"screwdriver_pickups")
	_create_aim_area()
	_create_outline_meshes()


func _process(_delta: float) -> void:
	_set_outline_visible(is_interaction_available())


func interact(interactor: Node = null) -> void:
	if not is_interaction_available():
		return
	_collect(interactor)


func should_show_interaction_prompt() -> bool:
	return is_interaction_available()


func get_interaction_prompt_text() -> String:
	return pickup_prompt


func is_interaction_available() -> bool:
	if _collected or not _is_being_aimed_at():
		return false
	var player := get_tree().get_first_node_in_group(&"player") as Node3D
	return player != null and player.global_position.distance_to(global_position) <= interaction_range


func _collect(interactor: Node = null) -> void:
	if _collected:
		return
	_collected = true

	var player := interactor if is_instance_valid(interactor) and interactor.is_in_group(&"player") \
		else get_tree().get_first_node_in_group(&"player")
	if player:
		if player.has_method("collect_screwdriver"):
			player.call("collect_screwdriver")
		elif "has_screwdriver" in player:
			player.set("has_screwdriver", true)

	var sequence := get_tree().get_first_node_in_group(&"room4_sequence")
	if is_instance_valid(sequence) and sequence.has_method(&"on_tool_found"):
		sequence.call(&"on_tool_found")
	elif has_node("/root/Captions"):
		Captions.show_task("Task: Fix the fuse")

	if has_node("/root/Captions"):
		await Captions.show_caption(collected_caption, 1.8)

	queue_free()


func _create_aim_area() -> void:
	_aim_area = Area3D.new()
	_aim_area.name = "ScrewdriverAimArea"
	_aim_area.collision_layer = AIM_COLLISION_LAYER
	_aim_area.collision_mask = 0
	var shape_node := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = Vector3(0.55, 0.45, 0.55)
	shape_node.shape = shape
	_aim_area.add_child(shape_node)
	add_child(_aim_area)


func _create_outline_meshes() -> void:
	_outline_material = ShaderMaterial.new()
	_outline_material.shader = OUTLINE_SHADER
	_outline_material.set_shader_parameter(&"outline_color", Color.WHITE)
	_outline_material.set_shader_parameter(&"outline_thickness", 0.008)

	for source_node: Node in find_children("*", "MeshInstance3D", true, false):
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


func _is_being_aimed_at() -> bool:
	var camera := get_viewport().get_camera_3d()
	if camera == null or _aim_area == null:
		return false
	var center := get_viewport().get_visible_rect().size * 0.5
	var origin := camera.project_ray_origin(center)
	var target := origin + camera.project_ray_normal(center) * interaction_range
	var aim_query := PhysicsRayQueryParameters3D.create(origin, target, AIM_COLLISION_LAYER)
	aim_query.collide_with_areas = true
	aim_query.collide_with_bodies = false
	var aim_hit := get_world_3d().direct_space_state.intersect_ray(aim_query)
	if aim_hit.is_empty() or aim_hit.get("collider") != _aim_area:
		return false

	var player := get_tree().get_first_node_in_group(&"player") as CollisionObject3D
	var excluded: Array[RID] = []
	if player != null:
		excluded.append(player.get_rid())
	excluded.append(get_rid())
	var blocker_query := PhysicsRayQueryParameters3D.create(
		origin,
		aim_hit.get("position", target),
		1,
		excluded
	)
	blocker_query.collide_with_areas = false
	blocker_query.collide_with_bodies = true
	return get_world_3d().direct_space_state.intersect_ray(blocker_query).is_empty()


func _set_outline_visible(should_be_visible: bool) -> void:
	if should_be_visible == _outline_visible:
		return
	_outline_visible = should_be_visible
	for outline_mesh: MeshInstance3D in _outline_meshes:
		if is_instance_valid(outline_mesh):
			outline_mesh.visible = should_be_visible
