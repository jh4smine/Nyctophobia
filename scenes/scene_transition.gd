extends CanvasLayer

const FADE_DURATION: float = 0.8
const BASEMENT_AMBIENCE: AudioStream = preload("res://assets/sounds/bsmnt ambiance.mp3")

var _fade_rect: ColorRect
var _transition_audio: AudioStreamPlayer
var _transition_running: bool = false


func _ready() -> void:
	layer = 128
	process_mode = Node.PROCESS_MODE_ALWAYS
	_fade_rect = ColorRect.new()
	_fade_rect.color = Color.BLACK
	_fade_rect.modulate.a = 0.0
	_fade_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_fade_rect.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(_fade_rect)
	_transition_audio = AudioStreamPlayer.new()
	_transition_audio.stream = BASEMENT_AMBIENCE
	_transition_audio.volume_db = -27.992
	_transition_audio.pitch_scale = 2.07
	add_child(_transition_audio)


func change_scene_with_fade(
	scene_path: String,
	play_basement_sound: bool = false,
	flush_lights_before_change: bool = false,
	resume_tree_after_change: bool = false,
	on_failure: Callable = Callable()
) -> bool:
	if _transition_running:
		if resume_tree_after_change:
			get_tree().paused = false
		if on_failure.is_valid():
			on_failure.call_deferred()
		return false
	_transition_running = true
	if play_basement_sound:
		_transition_audio.play()
	await _fade_to(1.0)
	var previous_light_states: Array[Dictionary] = []
	if flush_lights_before_change:
		previous_light_states = _disable_current_scene_lights()
		# Godot 4.7.1 logged a renderer crash while unpairing gameplay lights and
		# geometry during this transition. Let the light updates process and flush them
		# before SceneTree frees the old scene.
		await get_tree().process_frame
		RenderingServer.force_sync()
	var change_error := get_tree().change_scene_to_file(scene_path)
	if change_error != OK:
		push_error("Scene transition failed for %s (error %d)." % [scene_path, change_error])
		_restore_scene_lights(previous_light_states)
		await _fade_to(0.0)
		_transition_audio.stop()
		_transition_running = false
		if resume_tree_after_change:
			get_tree().paused = false
		if on_failure.is_valid():
			on_failure.call_deferred()
		return false
	if resume_tree_after_change:
		get_tree().paused = false
	await get_tree().process_frame
	await _fade_to(0.0)
	if play_basement_sound:
		_transition_audio.stop()
	_transition_running = false
	return true


func _fade_to(target_alpha: float) -> void:
	var tween := create_tween()
	tween.set_pause_mode(Tween.TWEEN_PAUSE_PROCESS)
	tween.tween_property(_fade_rect, "modulate:a", target_alpha, FADE_DURATION)
	await tween.finished


func _disable_current_scene_lights() -> Array[Dictionary]:
	var previous_states: Array[Dictionary] = []
	var current_scene := get_tree().current_scene
	if current_scene == null:
		return previous_states

	for node: Node in current_scene.find_children("*", "Light3D", true, false):
		var light := node as Light3D
		if light == null:
			continue
		previous_states.append({
			"light": light,
			"visible": light.visible,
			"cull_mask": light.light_cull_mask,
		})
		light.visible = false
		light.light_cull_mask = 0
	return previous_states


func _restore_scene_lights(previous_states: Array[Dictionary]) -> void:
	for state: Dictionary in previous_states:
		var light := state.get("light") as Light3D
		if not is_instance_valid(light):
			continue
		light.visible = bool(state.get("visible", true))
		light.light_cull_mask = int(state.get("cull_mask", 1))
