extends Node

@onready var basement_cam: Camera3D = get_tree().current_scene.find_child("BasementCam", true, false)
@onready var basement_door: Node = get_tree().current_scene.find_child("BasementDoor", true, false)
@onready var door_slam_sfx: AudioStreamPlayer3D = get_node_or_null("../BasementTrigger/DoorThud")
@onready var switch_sfx: AudioStreamPlayer3D = get_tree().current_scene.find_child("SwitchClick", true, false) as AudioStreamPlayer3D

var _triggered := false
var _player: Node
var _prev_cam: Camera3D
var _switch_flipped := false
var _battery_collected := false
var _battery_task_active := false
var _room3_entered := false
var _room3_peek_done := false
var _door3_opened := false
var _room3_battery_count := 0
var _room3_batteries_completed := false
var _room3_hide_guide_active := false
var _room3_hide_destination := Vector3.ZERO
var _room3_guide_mesh: MeshInstance3D
var _room3_guide_line: ImmediateMesh
var _room3_guide_material: StandardMaterial3D
var _room3_destination_marker: MeshInstance3D


func _process(_delta: float) -> void:
	if _room3_hide_guide_active:
		_update_room3_hide_guide()


func on_basement_switch_used() -> void:
	if _switch_flipped:
		return
	_switch_flipped = true

	if switch_sfx:
		switch_sfx.play()

	var bulbs := get_tree().get_nodes_in_group("basement_bulb")
	for bulb in bulbs:
		bulb.base_energy = 0.6
		bulb.emission_energy = 1.0
		bulb.set_on(true)
		bulb.flicker()

	await Captions.clear_task()

	var player := get_tree().get_first_node_in_group("player")
	if player and player.has_method("set_fast_battery_drain"):
		player.set_fast_battery_drain(true)

	await Captions.show_caption("Barely any light... these bulbs are practically dead.", 2.0)
	var caption_label: Label = Captions.get_node("Label") as Label
	var previous_alignment: HorizontalAlignment = caption_label.horizontal_alignment
	var previous_anchors := Vector4(
		caption_label.anchor_left,
		caption_label.anchor_top,
		caption_label.anchor_right,
		caption_label.anchor_bottom
	)
	var previous_offsets := Vector4(
		caption_label.offset_left,
		caption_label.offset_top,
		caption_label.offset_right,
		caption_label.offset_bottom
	)
	caption_label.anchor_left = 0.0
	caption_label.anchor_right = 1.0
	caption_label.anchor_top = 1.0
	caption_label.anchor_bottom = 1.0
	caption_label.offset_left = 24.0
	caption_label.offset_right = -24.0
	caption_label.offset_top = -112.0
	caption_label.offset_bottom = -84.0
	caption_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	await Captions.show_caption("And my flashlight battery is draining fast. I need to find a spare.", 2.2)
	caption_label.horizontal_alignment = previous_alignment
	caption_label.anchor_left = previous_anchors.x
	caption_label.anchor_top = previous_anchors.y
	caption_label.anchor_right = previous_anchors.z
	caption_label.anchor_bottom = previous_anchors.w
	caption_label.offset_left = previous_offsets.x
	caption_label.offset_top = previous_offsets.y
	caption_label.offset_right = previous_offsets.z
	caption_label.offset_bottom = previous_offsets.w

	if _battery_collected:
		_finish_battery_task()
		return
	_battery_task_active = true
	Captions.show_task("Task: Find battery", "clue: table")


func on_battery_found() -> void:
	if _door3_opened or _room3_entered or _room3_peek_done:
		_room3_battery_count += 1
		if _room3_battery_count >= 2 and _room3_peek_done:
			await _complete_room3_battery_task()
		return

	if _battery_collected:
		return
	_battery_collected = true
	if _battery_task_active:
		_finish_battery_task()

func _finish_battery_task() -> void:
	_battery_task_active = false
	await Captions.clear_task()
	await Captions.show_caption("Got a spare. This should keep me going.", 2.0)


func on_door3_opened() -> void:
	if _door3_opened or _room3_batteries_completed:
		return
	_door3_opened = true
	_room3_battery_count = 0
	await Captions.clear_task()


func are_room3_batteries_complete() -> bool:
	return _room3_batteries_completed


func _complete_room3_battery_task() -> void:
	if _room3_batteries_completed:
		return
	_room3_batteries_completed = true
	_hide_room3_hide_guide()
	await Captions.clear_task()
	Captions.show_task("Task: Find fusebox", "clue: next room")


func are_door3_tasks_complete() -> bool:

	if not (_triggered and _switch_flipped and _battery_collected):
		return false
	var intro := get_tree().current_scene.find_child("IntroSequence", true, false)
	return intro != null \
		and intro.has_method(&"has_completed_required_tasks") \
		and bool(intro.call(&"has_completed_required_tasks"))


func on_room3_entered() -> void:
	if _room3_entered:
		return
	_room3_entered = true
	_door3_opened = true
	await Captions.clear_task()
	Captions.show_task("Task: Hide behind the bed frame")
	_start_room3_hide_guide()
	await Captions.show_caption("I hear footsteps nearby... I shouldn't stay out in the open.", 2.0)


func on_room3_peek_cutscene_done() -> void:
	if _room3_peek_done:
		return
	_room3_peek_done = true
	_hide_room3_hide_guide()
	await Captions.clear_task()
	await Captions.show_caption("What is that thing... My flashlight won't last long down here.", 1.2, 0.025)
	await Captions.show_caption("I need to find those batteries quietly before it spots me.", 1.3, 0.025)
	if _room3_battery_count >= 2:
		await _complete_room3_battery_task()
	else:
		Captions.show_task("Find batteries", "Get at least 2 batteries")


func _start_room3_hide_guide() -> void:
	var active_scene := get_tree().current_scene
	if active_scene == null:
		return
	var hide_trigger := active_scene.find_child("ShelfHideTrigger", true, false) as Node3D
	var room3_root := active_scene.find_child("Room3", true, false) as Node3D
	if room3_root == null and active_scene.name == "Room3":
		room3_root = active_scene as Node3D
	if hide_trigger == null:
		return
	if room3_root != null:
		var destination_local := hide_trigger.position
		destination_local.y = 0.04
		_room3_hide_destination = room3_root.to_global(destination_local)
	else:
		_room3_hide_destination = hide_trigger.global_position + Vector3.DOWN * 0.92

	_room3_guide_material = StandardMaterial3D.new()
	_room3_guide_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_room3_guide_material.albedo_color = Color(0.25, 0.9, 1.0, 1.0)
	_room3_guide_material.emission_enabled = true
	_room3_guide_material.emission = Color(0.12, 0.55, 0.8, 1.0)

	_room3_guide_line = ImmediateMesh.new()
	_room3_guide_mesh = MeshInstance3D.new()
	_room3_guide_mesh.name = "Room3HideGuideLine"
	_room3_guide_mesh.mesh = _room3_guide_line
	_room3_guide_mesh.material_override = _room3_guide_material
	_room3_guide_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	active_scene.add_child(_room3_guide_mesh)

	var circle_mesh := TorusMesh.new()
	circle_mesh.inner_radius = 0.30
	circle_mesh.outer_radius = 0.38
	circle_mesh.rings = 32
	circle_mesh.ring_segments = 8
	_room3_destination_marker = MeshInstance3D.new()
	_room3_destination_marker.name = "Room3HideDestinationCircle"
	_room3_destination_marker.mesh = circle_mesh
	_room3_destination_marker.material_override = _room3_guide_material
	_room3_destination_marker.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	active_scene.add_child(_room3_destination_marker)
	_room3_destination_marker.global_position = _room3_hide_destination
	_room3_hide_guide_active = true
	_update_room3_hide_guide()


func _hide_room3_hide_guide() -> void:
	_room3_hide_guide_active = false
	if is_instance_valid(_room3_guide_mesh):
		_room3_guide_mesh.visible = false
	if is_instance_valid(_room3_destination_marker):
		_room3_destination_marker.visible = false


func _update_room3_hide_guide() -> void:
	if not is_instance_valid(_room3_guide_mesh) or _room3_guide_line == null:
		return
	var player := get_tree().get_first_node_in_group(&"player") as Node3D
	if player == null:
		return
	var line_start := player.global_position
	line_start.y = _room3_hide_destination.y + 0.025
	var line_end := _room3_hide_destination + Vector3.UP * 0.025
	var direction := line_end - line_start
	direction.y = 0.0
	if direction.length_squared() < 0.01:
		_room3_guide_line.clear_surfaces()
		return
	direction = direction.normalized()
	var half_width := Vector3(-direction.z, 0.0, direction.x) * 0.045
	var scene_root := get_tree().current_scene as Node3D
	if scene_root == null:
		return
	_room3_guide_line.clear_surfaces()
	_room3_guide_line.surface_begin(Mesh.PRIMITIVE_TRIANGLES, _room3_guide_material)
	for point: Vector3 in [line_start - half_width, line_start + half_width, line_end - half_width,
		line_end - half_width, line_start + half_width, line_end + half_width]:
		_room3_guide_line.surface_add_vertex(scene_root.to_local(point))
	_room3_guide_line.surface_end()



func _on_basement_trigger_body_entered(body: Node3D) -> void:
	if _triggered or not body.is_in_group("player"):
		return
	_triggered = true
	await _run_basement_intro()


func _run_basement_intro() -> void:
	await Captions.clear_task()

	if basement_door and basement_door.has_method("lock_door"):
		basement_door.lock_door()
	if door_slam_sfx:
		door_slam_sfx.play()

	await Captions.show_caption("Wait... did the door just lock?", 1.8)
	_focus_basement()
	await Captions.show_caption("It's pitch black down here.", 1.8)
	await Captions.show_caption("I need to find the light switch.", 2.0)
	_release_focus()

	Captions.show_task("Task: Find the lightswitch")


func _focus_basement() -> void:
	_player = get_tree().get_first_node_in_group("player")
	_prev_cam = get_viewport().get_camera_3d()
	if basement_cam == null:
		return
	if _player:
		_player.set_physics_process(false)
		_player.set_process_unhandled_input(false)
	basement_cam.make_current()
	var forward := -basement_cam.global_transform.basis.z
	var tw := create_tween()
	tw.tween_property(basement_cam, "global_position", basement_cam.global_position + forward * 0.5, 4.0)


func _release_focus() -> void:
	if _prev_cam:
		_prev_cam.make_current()
	if _player:
		_player.set_physics_process(true)
		_player.set_process_unhandled_input(true)

func _on_room_3_entry_trigger_body_entered(body: Node3D) -> void:
	pass # Replace with function body.
