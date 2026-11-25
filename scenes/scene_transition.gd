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


func change_scene_with_fade(scene_path: String, play_basement_sound: bool = false) -> void:
	if _transition_running:
		return
	_transition_running = true
	if play_basement_sound:
		_transition_audio.play()
	await _fade_to(1.0)
	var change_error := get_tree().change_scene_to_file(scene_path)
	if change_error != OK:
		push_error("Scene transition failed for %s (error %d)." % [scene_path, change_error])
		await _fade_to(0.0)
		_transition_audio.stop()
		_transition_running = false
		return
	await get_tree().process_frame
	await _fade_to(0.0)
	if play_basement_sound:
		_transition_audio.stop()
	_transition_running = false


func _fade_to(target_alpha: float) -> void:
	var tween := create_tween()
	tween.set_pause_mode(Tween.TWEEN_PAUSE_PROCESS)
	tween.tween_property(_fade_rect, "modulate:a", target_alpha, FADE_DURATION)
	await tween.finished
