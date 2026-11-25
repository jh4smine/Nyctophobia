extends Node

@onready var basement_cam: Camera3D = get_tree().current_scene.find_child("BasementCam", true, false)
@onready var basement_door: Node = get_tree().current_scene.find_child("BasementDoor", true, false)
@onready var door_slam_sfx: AudioStreamPlayer3D = get_node_or_null("../BasementTrigger/DoorThud")
@onready var basement_light: OmniLight3D = _get_basement_light()
@onready var switch_sfx: AudioStreamPlayer3D = get_tree().current_scene.find_child("SwitchClick", true, false) as AudioStreamPlayer3D

var _triggered := false
var _player: Node
var _prev_cam: Camera3D
var _switch_flipped := false

func _get_basement_light() -> OmniLight3D:
	var light := get_tree().current_scene.find_child("OmniLight3D", true, false)
	return light as OmniLight3D

func _ready() -> void:
	if basement_light:
		basement_light.visible = false
		basement_light.light_energy = 0.0

func on_basement_switch_used() -> void:
	if _switch_flipped:
		return
	_switch_flipped = true

	if switch_sfx:
		switch_sfx.play()

	if basement_light == null:
		basement_light = _get_basement_light()

	if basement_light:
		basement_light.visible = true
		basement_light.light_energy = 1.5
	else:
		push_warning("basement_light is null; check ceilingLight2/OmniLight3D.")

	await Captions.clear_task()

	var player := get_tree().get_first_node_in_group("player")
	if player and player.has_method("set_fast_battery_drain"):
		player.set_fast_battery_drain(true)

	await Captions.show_caption("Barely any light... these bulbs are practically dead.", 2.0)
	await Captions.show_caption("And my flashlight battery is draining fast. I need to find a spare.", 2.2)
	Captions.show_task("Task: Find battery")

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
		push_warning("BasementCam not found")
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
