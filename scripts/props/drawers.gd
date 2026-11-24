extends MeshInstance3D

@export var open_offset: Vector3 = Vector3(0.0, 0.0, 0.35)
@export var open_time: float = 0.4
@export var open_sound: AudioStream
@export var close_sound: AudioStream
@export var open_distance: float = 0.32
@export var flip_direction: bool = false

var is_open := false
var _closed_pos: Vector3
var _tween: Tween
var _sfx := AudioStreamPlayer3D.new()
var _trigger_area: Area3D
var _outline_mesh: MeshInstance3D
var _outline_visible := false


func _ready() -> void:
	add_to_group(&"interactable_drawers")
	_closed_pos = position
	add_child(_sfx)

	# Build an Area3D sized tightly to this drawer's mesh bounds so raycasts hit it cleanly
	_trigger_area = Area3D.new()
	_trigger_area.collision_layer = 2  # Dedicated interaction layer so walls/dresser body don't block it
	_trigger_area.collision_mask = 0
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	var aabb := get_aabb()
	box.size = aabb.size + Vector3(0.02, 0.02, 0.04)
	shape.shape = box
	shape.position = aabb.get_center()
	_trigger_area.add_child(shape)
	add_child(_trigger_area)
	var outline_material := ShaderMaterial.new()
	outline_material.shader = preload("res://player/flashlight_pickup_outline.gdshader")
	outline_material.set_shader_parameter(&"outline_thickness", 0.003)
	_outline_mesh = MeshInstance3D.new()
	_outline_mesh.name = "%sOutline" % name
	_outline_mesh.mesh = mesh
	_outline_mesh.material_override = outline_material
	_outline_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_outline_mesh.transform = transform
	_outline_mesh.visible = false
	get_parent().add_child(_outline_mesh)


func _process(_delta: float) -> void:
	var targeted := is_targeted() and not _flashlight_pickup_has_priority()
	if targeted != _outline_visible:
		_outline_visible = targeted
		_outline_mesh.visible = targeted


func is_targeted() -> bool:
	return _is_looking_at_this_drawer()


func _input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		var mouse_event := event as InputEventMouseButton
		if mouse_event.button_index == MOUSE_BUTTON_LEFT and mouse_event.pressed:
			if _flashlight_pickup_has_priority():
				return
			if _is_looking_at_this_drawer():
				interact()
				get_viewport().set_input_as_handled()


func _flashlight_pickup_has_priority() -> bool:
	for candidate: Node in get_tree().get_nodes_in_group(&"flashlight_pickups"):
		if not is_instance_valid(candidate) or not candidate.has_method(&"is_interaction_available"):
			continue
		if bool(candidate.call(&"is_interaction_available")):
			return true
	return false


func _is_looking_at_this_drawer() -> bool:
	var cam := get_viewport().get_camera_3d()
	if cam == null:
		return false
	var center := get_viewport().get_visible_rect().size * 0.5
	var from := cam.project_ray_origin(center)
	var to := from + cam.project_ray_normal(center) * 2.5
	# Query ONLY layer 2 (value = 2) with areas enabled so walls/player/dresser frame never block the click
	var query := PhysicsRayQueryParameters3D.create(from, to, 2)
	query.collide_with_areas = true
	query.collide_with_bodies = false
	var hit := get_world_3d().direct_space_state.intersect_ray(query)
	return not hit.is_empty() and hit["collider"] == _trigger_area


func interact() -> void:
	is_open = not is_open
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
	_sfx.stream = open_sound if is_open else close_sound
	if _sfx.stream:
		_sfx.play()
