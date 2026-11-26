extends Node

const CUTSCENE_SKIP_PROMPT = preload("res://cutscenes/cutscene_skip_prompt.gd")

@onready var radio_sfx: AudioStreamPlayer = $"../Radio/RadioStatic"
@onready var living_room: Node = $"../NavigationRegion3D/LivingRoom"
@onready var blackout_moonlight: OmniLight3D = get_node_or_null("../BlackoutMoonlight") as OmniLight3D
@onready var radio_cam: Camera3D = get_tree().current_scene.find_child("RadioCam", true, false)
@onready var switch_sfx: AudioStreamPlayer = get_node_or_null("../LightSwitch/SwitchClick")

const MOONLIGHT_COLOR := Color(0.16, 0.22, 0.37, 1.0)
const MOONLIGHT_ENERGY: float = 0.61
const MOONLIGHT_VISUAL_LAYER: int = 2
const FLICKER_SCENE_POWER: float = 0.12
const FLICKER_DARK_POWER: float = 0.02
const FLICKER_PEAK_POWER: float = 0.35
const FLICKER_DIM_TRANSITION_SECONDS: float = 0.8

var _lights: Array = []
var _light_base := {}
var _emissive: Array = []
var _player: Node
var _prev_cam: Camera3D
var _started := false
var _intro_done := false
var _flashlight_found := false
var _original_room_layers: Dictionary = {}
var _moonlight_tween: Tween
var _radio_focus_tween: Tween
var _radio_skip_prompt: Node
var _radio_skip_requested: bool = false

func _ready() -> void:
	_prepare_lights()
	_set_power(0.0)
	_enable_blackout_moonlight()
	await get_tree().create_timer(1.5).timeout
	if not _started:
		await Captions.show_caption("Now..where's the light switch...", 2.0)
		if not _started:
			Captions.show_task("TASK: TURN ON THE LIGHTS", "clue: switch")

func turn_on_lights() -> void:
	if _started:
		return
	_started = true
	if switch_sfx:
		switch_sfx.play()
	_set_power(1.0)
	_fade_blackout_moonlight()
	await get_tree().create_timer(1.5).timeout
	await _run_intro()

func _enable_blackout_moonlight() -> void:
	if living_room == null or blackout_moonlight == null:
		return
	for node in living_room.find_children("*", "VisualInstance3D", true, false):
		var visual := node as VisualInstance3D
		_original_room_layers[visual] = visual.layers
		visual.layers |= MOONLIGHT_VISUAL_LAYER
	blackout_moonlight.light_cull_mask = MOONLIGHT_VISUAL_LAYER
	blackout_moonlight.light_color = MOONLIGHT_COLOR
	blackout_moonlight.light_energy = MOONLIGHT_ENERGY
	var player := get_tree().get_first_node_in_group("player") as Node3D
	if player != null:
		# Keep the fill below the ceiling and close to the player's view so room geometry
		# cannot block it before it reaches the floor, furniture, and switch.
		blackout_moonlight.global_position = player.global_position + Vector3(0.0, -0.3, 0.0)

func _fade_blackout_moonlight() -> void:
	if blackout_moonlight == null:
		_restore_room_layers()
		return
	if _moonlight_tween != null and _moonlight_tween.is_running():
		_moonlight_tween.kill()
	_moonlight_tween = create_tween().set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	_moonlight_tween.tween_property(blackout_moonlight, "light_energy", 0.0, 0.65)
	_moonlight_tween.finished.connect(_finish_blackout_moonlight)

func _finish_blackout_moonlight() -> void:
	_restore_room_layers()
	if blackout_moonlight != null:
		blackout_moonlight.visible = false

func _restore_room_layers() -> void:
	for visual_key in _original_room_layers.keys():
		var visual := visual_key as VisualInstance3D
		if is_instance_valid(visual):
			visual.layers = int(_original_room_layers[visual_key])
	_original_room_layers.clear()

func _run_intro() -> void:
	await Captions.show_caption("Long day.", 1.2)
	await Captions.show_caption("I should eat something before going to bed.", 1.5)
	await get_tree().create_timer(1.0).timeout

	_radio_skip_requested = false
	_focus_radio()
	radio_sfx.play()
	_radio_skip_prompt = CUTSCENE_SKIP_PROMPT.new()
	add_child(_radio_skip_prompt)
	_radio_skip_prompt.setup_for_callback(Callable(self, "_skip_radio_segment"))
	var radio_lines: Array[Array] = [
		["[Radio] Severe storm warning for the area.", 1.8, 0.03],
		["[Radio] Heavy rain and thunderstorms expected through the night.", 1.6, 0.03],
		["[Radio] Stay indoors... and keep your flashlights ready.", 2.4, 0.03],
		["[Radio] ...stay inside.", 1.8, 0.06],
	]
	for radio_line: Array in radio_lines:
		if _radio_skip_requested:
			break
		await Captions.show_caption(str(radio_line[0]), float(radio_line[1]), float(radio_line[2]))
	if not _radio_skip_requested and radio_sfx.playing:
		await radio_sfx.finished
	if is_instance_valid(_radio_skip_prompt):
		_radio_skip_prompt.queue_free()
	_radio_skip_prompt = null
	_release_focus()
	await Captions.show_caption("Great. Just what I needed.", 1.2)

	await flicker_lights()
	await Captions.show_caption("...Of course.", 1.2)
	await Captions.show_caption("Where did I put that flashlight?", 2.0)
	Captions.show_task("Task: Find the flashlight", "clue: drawers")
	_intro_done = true

# Call this from the flashlight pickup (see the note below)
func on_flashlight_found() -> void:
	if _flashlight_found:
		return
	_flashlight_found = true
	while not _intro_done:
		await get_tree().create_timer(0.2).timeout
	await Captions.show_caption("Found it.", 1.5)
	await Captions.show_caption("Might as well check the fuse box.", 2.0)

	Captions.show_task("Task: Find basement entrance", "clue: explore the room")


func has_completed_required_tasks() -> bool:
	return _started and _flashlight_found

func _focus_radio() -> void:
	_player = get_tree().get_first_node_in_group("player")
	_prev_cam = get_viewport().get_camera_3d()
	if radio_cam == null:
		push_warning("RadioCam not found")
		return
	if _player:
		_player.set_physics_process(false)
		_player.set_process_unhandled_input(false)
	radio_cam.make_current()
	var forward := -radio_cam.global_transform.basis.z
	_radio_focus_tween = create_tween()
	_radio_focus_tween.tween_property(radio_cam, "global_position", radio_cam.global_position + forward * 0.4, 12.0)

func _release_focus() -> void:
	if _radio_focus_tween != null and _radio_focus_tween.is_running():
		_radio_focus_tween.kill()
	if _prev_cam:
		_prev_cam.make_current()
	if _player:
		_player.set_physics_process(true)
		_player.set_process_unhandled_input(true)


func _skip_radio_segment() -> void:
	_radio_skip_requested = true
	if radio_sfx.playing:
		radio_sfx.stop()
	Captions.clear_caption()
	_release_focus()
	if is_instance_valid(_radio_skip_prompt):
		_radio_skip_prompt.queue_free()
	_radio_skip_prompt = null

func _prepare_lights() -> void:
	if living_room == null:
		push_warning("LivingRoom not found")
		return
	for n in living_room.find_children("*", "Light3D", true, false):
		if n.name != "Lightning":
			_lights.append(n)
			_light_base[n] = n.light_energy
	for m in living_room.find_children("*", "MeshInstance3D", true, false):
		var mi := m as MeshInstance3D
		if mi.mesh == null:
			continue
		for i in mi.mesh.get_surface_count():
			var mat := mi.get_active_material(i) as StandardMaterial3D
			if mat and mat.emission_enabled:
				var copy := mat.duplicate() as StandardMaterial3D
				mi.set_surface_override_material(i, copy)
				_emissive.append({"mat": copy, "base": copy.emission_energy_multiplier})
	print("lights found: ", _lights.size(), " | emissive found: ", _emissive.size())

func _set_power(level: float) -> void:
	for l in _lights:
		l.light_energy = _light_base[l] * level
	for e in _emissive:
		e["mat"].emission_energy_multiplier = e["base"] * level

func flicker_lights() -> void:
	var dim_tween := create_tween().set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	dim_tween.tween_method(_set_power, 1.0, FLICKER_SCENE_POWER, FLICKER_DIM_TRANSITION_SECONDS)
	await dim_tween.finished
	for i in 6:
		_set_power(FLICKER_DARK_POWER)
		await get_tree().create_timer(randf_range(0.05, 0.2)).timeout
		_set_power(FLICKER_PEAK_POWER)
		await get_tree().create_timer(randf_range(0.05, 0.3)).timeout
	_set_power(FLICKER_SCENE_POWER)
