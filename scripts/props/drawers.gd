extends MeshInstance3D

@export var open_offset: Vector3 = Vector3(0.0, 0.0, 0.35)
@export var open_time: float = 0.4
@export_range(0.8, 2.0, 0.05) var interaction_range: float = 1.25
@export var open_sound: AudioStream
@export var close_sound: AudioStream
@export var open_distance: float = 0.32
@export var flip_direction: bool = false
@export var show_outline: bool = true

var is_open := false
var _open_motion_complete := false
var _closed_pos: Vector3
var _tween: Tween
var _sfx := AudioStreamPlayer3D.new()
var _trigger_area: Area3D
var _outline_edges: Array[MeshInstance3D] = []
var _outline_material: StandardMaterial3D
var _outline_visible := false

@onready var _open_sfx: Node = get_parent().get_node_or_null("draweropen")
@onready var _close_sfx: Node = get_parent().get_node_or_null("drawerclose")


func _ready() -> void:
	add_to_group(&"interactable_drawers")
	_closed_pos = position
	var needs_fallback_sfx := (_open_sfx == null and open_sound != null) \
		or (_close_sfx == null and close_sound != null)
	if needs_fallback_sfx:
		var existing_sfx := get_node_or_null("DrawerSFX") as AudioStreamPlayer3D
		if existing_sfx != null:
			_sfx = existing_sfx
		else:
			_sfx.name = "DrawerSFX"
			call_deferred("add_child", _sfx)

	# Build an Area3D sized tightly to this drawer's mesh bounds so raycasts hit it cleanly
	_trigger_area = get_node_or_null("DrawerInteractionArea") as Area3D
	if _trigger_area == null:
		_trigger_area = Area3D.new()
		_trigger_area.name = "DrawerInteractionArea"
		_trigger_area.collision_layer = 2  # Dedicated interaction layer so walls/dresser body don't block it
		_trigger_area.collision_mask = 0
		var shape := CollisionShape3D.new()
		var box := BoxShape3D.new()
		var aabb := get_aabb()
		box.size = aabb.size + Vector3(0.02, 0.02, 0.04)
		shape.shape = box
		shape.position = aabb.get_center()
		_trigger_area.add_child(shape)
		call_deferred("add_child", _trigger_area)

	# Remove the old sibling proxy if this scene was reloaded while it was still present.
	var obsolete_outline := get_parent().get_node_or_null("%sOutline" % name)
	if obsolete_outline is MeshInstance3D:
		obsolete_outline.queue_free()
	_create_front_outline_edges()


func _process(_delta: float) -> void:
	var targeted := is_targeted() and not _pickup_has_priority()
	if targeted != _outline_visible:
		_outline_visible = targeted
		for edge: MeshInstance3D in _outline_edges:
			if is_instance_valid(edge):
				edge.visible = targeted


func _create_front_outline_edges() -> void:
	_outline_edges.clear()
	if not show_outline:
		return
	_outline_material = StandardMaterial3D.new()
	_outline_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_outline_material.albedo_color = Color.WHITE
	var aabb := get_aabb()
	var slide_direction := Vector3.FORWARD if aabb.size.z <= aabb.size.x else Vector3.RIGHT
	if flip_direction:
		slide_direction = -slide_direction
	var normal_axis := 0 if not is_zero_approx(slide_direction.x) else 2
	var axis_a := 1 if normal_axis == 0 else 0
	var axis_b := 2 if normal_axis == 0 else 1
	var edge_width := 0.025
	var edge_depth := 0.008
	var center := aabb.get_center()
	var front_face := aabb.position[normal_axis]
	if slide_direction[normal_axis] > 0.0:
		front_face += aabb.size[normal_axis]
	center[normal_axis] = front_face + slide_direction[normal_axis] * edge_depth * 0.5

	var long_edge_size := Vector3.ZERO
	long_edge_size[normal_axis] = edge_depth
	long_edge_size[axis_a] = aabb.size[axis_a]
	long_edge_size[axis_b] = edge_width
	var edge_position := center
	edge_position[axis_b] = aabb.position[axis_b] + edge_width * 0.5
	_add_outline_edge("OutlineEdgeA", long_edge_size, edge_position)
	edge_position = center
	edge_position[axis_b] = aabb.position[axis_b] + aabb.size[axis_b] - edge_width * 0.5
	_add_outline_edge("OutlineEdgeB", long_edge_size, edge_position)

	var short_edge_size := Vector3.ZERO
	short_edge_size[normal_axis] = edge_depth
	short_edge_size[axis_a] = edge_width
	short_edge_size[axis_b] = maxf(aabb.size[axis_b] - edge_width * 2.0, edge_width)
	edge_position = center
	edge_position[axis_a] = aabb.position[axis_a] + edge_width * 0.5
	_add_outline_edge("OutlineEdgeC", short_edge_size, edge_position)
	edge_position = center
	edge_position[axis_a] = aabb.position[axis_a] + aabb.size[axis_a] - edge_width * 0.5
	_add_outline_edge("OutlineEdgeD", short_edge_size, edge_position)


func _add_outline_edge(edge_name: String, edge_size: Vector3, edge_position: Vector3) -> void:
	var edge := get_node_or_null(edge_name) as MeshInstance3D
	if edge == null:
		edge = MeshInstance3D.new()
		edge.name = edge_name
		call_deferred("add_child", edge)
	var edge_mesh := BoxMesh.new()
	edge_mesh.size = edge_size
	edge.mesh = edge_mesh
	edge.material_override = _outline_material
	edge.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	edge.position = edge_position
	edge.visible = false
	_outline_edges.append(edge)


func is_targeted() -> bool:
	return _is_looking_at_this_drawer()


func is_fully_open() -> bool:
	return is_open and _open_motion_complete and (_tween == null or not _tween.is_running())


func _input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		var mouse_event := event as InputEventMouseButton
		if mouse_event.button_index == MOUSE_BUTTON_LEFT and mouse_event.pressed:
			if _pickup_has_priority():
				return
			if _is_looking_at_this_drawer():
				interact()
				get_viewport().set_input_as_handled()


func _pickup_has_priority() -> bool:
	for group_name: StringName in [&"flashlight_pickups", &"battery_pickups", &"screwdriver_pickups"]:
		for candidate: Node in get_tree().get_nodes_in_group(group_name):
			if not is_instance_valid(candidate):
				continue
			if candidate.has_method(&"is_interaction_available") \
				and bool(candidate.call(&"is_interaction_available")):
				return true
			if candidate.has_method(&"is_being_aimed_at") \
				and bool(candidate.call(&"is_being_aimed_at")):
				return true
	return false


func _is_looking_at_this_drawer() -> bool:
	var cam := get_viewport().get_camera_3d()
	if cam == null:
		return false
	var center := get_viewport().get_visible_rect().size * 0.5
	var from := cam.project_ray_origin(center)
	var to := from + cam.project_ray_normal(center) * interaction_range
	# Target only drawer areas, then verify world geometry does not occlude the hit.
	var query := PhysicsRayQueryParameters3D.create(from, to, 2)
	query.collide_with_areas = true
	query.collide_with_bodies = false
	var hit := get_world_3d().direct_space_state.intersect_ray(query)
	if hit.is_empty() or hit["collider"] != _trigger_area:
		return false
	var player := get_tree().get_first_node_in_group(&"player") as CollisionObject3D
	var excluded: Array[RID] = []
	if player != null:
		excluded.append(player.get_rid())
	var drawer_body := get_node_or_null("StaticBody3D") as CollisionObject3D
	if drawer_body != null:
		excluded.append(drawer_body.get_rid())
	var blocker_query := PhysicsRayQueryParameters3D.create(
		from,
		hit["position"],
		1,
		excluded
	)
	blocker_query.collide_with_areas = false
	return get_world_3d().direct_space_state.intersect_ray(blocker_query).is_empty()


func interact() -> void:
	is_open = not is_open
	_open_motion_complete = false
	if _tween:
		_tween.kill()

	var aabb := get_aabb()
	# Pick the shallowest horizontal axis (front-to-back depth) automatically
	var local_dir := Vector3.FORWARD if aabb.size.z <= aabb.size.x else Vector3.RIGHT
	if flip_direction:
		local_dir = -local_dir
	# Rotate the local pull direction by the drawer's own rotation
	var slide_offset := (transform.basis * local_dir).normalized() * open_distance

	var target := _closed_pos + (slide_offset if is_open else Vector3.ZERO)
	_tween = create_tween().set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	_tween.tween_property(self, "position", target, open_time)
	_tween.tween_callback(_mark_open_motion_complete.bind(is_open))
	var sfx: Node = _open_sfx if is_open else _close_sfx
	if sfx != null and sfx.has_method("play"):
		if sfx is Node3D:
			(sfx as Node3D).global_position = to_global(aabb.get_center())
		sfx.set("pitch_scale", randf_range(0.95, 1.05))
		sfx.call("play")
	else:
		_sfx.stream = open_sound if is_open else close_sound
		if _sfx.stream:
			_sfx.pitch_scale = randf_range(0.95, 1.05)
			_sfx.play()


func _mark_open_motion_complete(open_state: bool) -> void:
	_open_motion_complete = is_open and open_state
