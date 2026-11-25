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
var _door3_opened := false
var _room3_entered := false
var _room3_peek_done := false
var _room3_battery_count := 0
var _room3_task_stage := 0
# 0 = none, 1 = hide behind bed, 2 = find scattered batteries, 3 = batteries complete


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
	if _room3_entered or _door3_opened:
		if _room3_task_stage >= 3:
			return
		_room3_battery_count += 1
		if _room3_battery_count >= 2:
			_room3_task_stage = 3
			_door3_opened = false
			await Captions.clear_task()
			Captions.show_task("Task complete: Batteries found")
		elif _room3_task_stage >= 2:
			await Captions.clear_task()
			Captions.show_task("Task: Find scattered batteries (1/2)")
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
	if not _room3_entered:
		Captions.show_task("Task: Find the way forward")


func on_door3_opened() -> void:
	if _door3_opened:
		return
	_door3_opened = true
	_room3_battery_count = 0
	if _room3_task_stage == 0:
		await Captions.clear_task()
		Captions.show_task("Task: Find more batteries", "clue: Room 3")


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
	if _room3_task_stage < 1:
		_room3_task_stage = 1
	await Captions.clear_task()
	await Captions.show_caption("I hear footsteps nearby... I shouldn't stay out in the open.", 2.0)
	if _room3_task_stage == 1:
		Captions.show_task("Task: Hide behind the bed frame")


func on_room3_peek_cutscene_done() -> void:
	if _room3_peek_done:
		return
	_room3_peek_done = true
	if _room3_task_stage < 2:
		_room3_task_stage = 2
	await Captions.clear_task()
	await Captions.show_caption("What is that thing... My flashlight won't last long down here.", 2.0)
	await Captions.show_caption("I need to find those batteries quietly before it spots me.", 2.2)
	if _room3_task_stage == 2:
		Captions.show_task("Task: Find scattered batteries")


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
