extends Area3D

@export var is_task_battery := false
@export_range(0.5, 4.0, 0.1) var outline_range: float = 2.2

const OUTLINE_SHADER: Shader = preload("res://player/flashlight_pickup_outline.gdshader")
const OUTLINE_COLLISION_LAYER: int = 4
const WORLD_COLLISION_LAYER: int = 1

var _aim_area: Area3D
var _outline_material: ShaderMaterial
var _outline_meshes: Array[MeshInstance3D] = []
var _outline_visible: bool = false

func _ready() -> void:
	add_to_group("battery_pickups")
	tree_exiting.connect(_on_tree_exiting)
	_create_aim_area()
	_create_outline_meshes()


func _process(_delta: float) -> void:
	_set_outline_visible(_is_being_aimed_at())


func is_being_aimed_at() -> bool:
	return _outline_visible


func _create_aim_area() -> void:
	_aim_area = Area3D.new()
	_aim_area.name = "BatteryAimArea"
	_aim_area.collision_layer = OUTLINE_COLLISION_LAYER
	_aim_area.collision_mask = 0
	var shape_node := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = Vector3(0.14, 0.14, 0.14)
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
	var from := camera.project_ray_origin(center)
	var to := from + camera.project_ray_normal(center) * outline_range
	var aim_query := PhysicsRayQueryParameters3D.create(from, to, OUTLINE_COLLISION_LAYER)
	aim_query.collide_with_areas = true
	aim_query.collide_with_bodies = false
	var target_hit := get_world_3d().direct_space_state.intersect_ray(aim_query)
	if target_hit.is_empty() or target_hit.get("collider") != _aim_area:
		return false

	var player := get_tree().get_first_node_in_group(&"player")
	if player == null and get_tree().current_scene != null:
		player = get_tree().current_scene.find_child("Player", true, false)
	var excluded: Array[RID] = []
	if player is CollisionObject3D:
		excluded.append((player as CollisionObject3D).get_rid())
	var ancestor: Node = get_parent()
	while ancestor != null:
		if ancestor is CollisionObject3D:
			excluded.append((ancestor as CollisionObject3D).get_rid())
		ancestor = ancestor.get_parent()
	var target_position: Vector3 = target_hit.get("position", to)
	var blocker_query := PhysicsRayQueryParameters3D.create(
		from,
		target_position,
		WORLD_COLLISION_LAYER,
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

func _on_tree_exiting() -> void:
	if not is_task_battery:
		return
	var tree := get_tree()
	if tree == null or tree.current_scene == null:
		return
	var seq := tree.current_scene.find_child("BasementSequence", true, false)
	if seq and seq.has_method("on_battery_found"):
		seq.on_battery_found()
