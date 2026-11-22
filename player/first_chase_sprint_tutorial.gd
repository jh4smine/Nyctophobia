extends CanvasLayer

const CINEMATIC_TIME_SCALE: float = 0.30
const PROMPT_DELAY: float = 0.18
const PROMPT_FADE_DURATION: float = 0.42
const PROMPT_SLIDE_DISTANCE: float = 10.0
const BLUR_ATTACK_DURATION: float = 0.22

@export_group("Cinematic Effects")
@export_range(0.0, 0.75, 0.01) var maximum_darkness_opacity: float = 0.50
@export_range(0.0, 0.7, 0.01) var maximum_vignette_intensity: float = 0.22
@export_range(0.3, 1.0, 0.01) var vignette_radius: float = 0.58
@export_range(0.1, 0.8, 0.01) var vignette_feather: float = 0.42
@export_range(0.0, 0.25, 0.005) var maximum_blur_strength: float = 0.14
@export_range(0.0, 0.25, 0.005) var prompt_blur_strength: float = 0.08
@export_range(0.0, 0.5, 0.01) var blur_center_sharpness: float = 0.18
@export_range(0.5, 2.5, 0.05) var peripheral_blur_falloff: float = 1.35
@export_range(0.0, 1.0, 0.01) var maximum_blur_fade_intensity: float = 0.88
@export_range(0.0, 1.0, 0.01) var prompt_blur_fade_intensity: float = 0.72
@export var blur_focal_point: Vector2 = Vector2(0.5, 0.5)
@export_range(0.1, 2.0, 0.05) var cinematic_transition_duration: float = 0.85
@export_range(0.1, 2.0, 0.05) var effect_fade_out_duration: float = 0.65
@export_group("Tutorial Audio")
@export_range(-30.0, 0.0, 0.5) var bass_drop_volume_db: float = -10.0

@onready var _visual_root: Control = $VisualRoot
@onready var _dimmer: ColorRect = $VisualRoot/Dimmer
@onready var _prompt_row: HBoxContainer = $VisualRoot/PromptRow
@onready var _dimmer_material: ShaderMaterial = _dimmer.material as ShaderMaterial
@onready var _bass_drop_player: AudioStreamPlayer = $BassDropSound

var _active: bool = false
var _completing: bool = false
var _has_activated: bool = false
var _owns_time_scale: bool = false
var _original_time_scale: float = 1.0
var _prompt_top_offset: float = 0.0
var _prompt_bottom_offset: float = 0.0
var _cinematic_tween: Tween
var _prompt_delay_tween: Tween
var _prompt_tween: Tween
var _blur_tween: Tween
var _completion_tween: Tween


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_prompt_top_offset = _prompt_row.offset_top
	_prompt_bottom_offset = _prompt_row.offset_bottom
	_dimmer_material.set_shader_parameter("darkness_opacity", 0.0)
	_dimmer_material.set_shader_parameter("vignette_intensity", 0.0)
	_dimmer_material.set_shader_parameter("vignette_radius", vignette_radius)
	_dimmer_material.set_shader_parameter("vignette_feather", vignette_feather)
	_dimmer_material.set_shader_parameter("radial_blur_strength", 0.0)
	_dimmer_material.set_shader_parameter("center_sharpness", blur_center_sharpness)
	_dimmer_material.set_shader_parameter("peripheral_blur_falloff", peripheral_blur_falloff)
	_dimmer_material.set_shader_parameter("blur_fade_intensity", 0.0)
	var safe_focal_point := Vector2(
		clampf(blur_focal_point.x, 0.0, 1.0),
		clampf(blur_focal_point.y, 0.0, 1.0)
	)
	_dimmer_material.set_shader_parameter("focal_point", safe_focal_point)
	_bass_drop_player.volume_db = bass_drop_volume_db


func activate() -> void:
	if _active or _completing or _has_activated:
		return

	_has_activated = true
	_active = true
	_owns_time_scale = true
	_original_time_scale = Engine.time_scale
	_visual_root.visible = true
	_dimmer_material.set_shader_parameter("darkness_opacity", 0.0)
	_dimmer_material.set_shader_parameter("vignette_intensity", 0.0)
	_dimmer_material.set_shader_parameter("radial_blur_strength", 0.0)
	_dimmer_material.set_shader_parameter("blur_fade_intensity", 0.0)
	_prompt_row.modulate.a = 0.0
	_prompt_row.offset_top = _prompt_top_offset + PROMPT_SLIDE_DISTANCE
	_prompt_row.offset_bottom = _prompt_bottom_offset + PROMPT_SLIDE_DISTANCE
	_bass_drop_player.play()

	_cinematic_tween = create_tween()
	_cinematic_tween.set_pause_mode(Tween.TWEEN_PAUSE_PROCESS)
	_cinematic_tween.set_ignore_time_scale(true)
	_cinematic_tween.set_trans(Tween.TRANS_SINE)
	_cinematic_tween.set_ease(Tween.EASE_OUT)
	_cinematic_tween.set_parallel(true)
	_cinematic_tween.tween_method(
		_set_gameplay_time_scale,
		_original_time_scale,
		CINEMATIC_TIME_SCALE,
		cinematic_transition_duration
	)
	_cinematic_tween.tween_property(
		_dimmer_material,
		"shader_parameter/darkness_opacity",
		maximum_darkness_opacity,
		cinematic_transition_duration
	)
	_cinematic_tween.tween_property(
		_dimmer_material,
		"shader_parameter/vignette_intensity",
		maximum_vignette_intensity,
		cinematic_transition_duration
	)

	var blur_attack_duration: float = minf(BLUR_ATTACK_DURATION, cinematic_transition_duration * 0.4)
	var blur_release_duration: float = maxf(cinematic_transition_duration - blur_attack_duration, 0.05)
	_blur_tween = create_tween()
	_blur_tween.set_pause_mode(Tween.TWEEN_PAUSE_PROCESS)
	_blur_tween.set_ignore_time_scale(true)
	_blur_tween.set_trans(Tween.TRANS_SINE)
	_blur_tween.set_ease(Tween.EASE_OUT)
	_blur_tween.set_parallel(true)
	_blur_tween.tween_property(
		_dimmer_material,
		"shader_parameter/radial_blur_strength",
		maximum_blur_strength,
		blur_attack_duration
	)
	_blur_tween.tween_property(
		_dimmer_material,
		"shader_parameter/blur_fade_intensity",
		maximum_blur_fade_intensity,
		blur_attack_duration
	)
	_blur_tween.set_parallel(false)
	_blur_tween.tween_property(
		_dimmer_material,
		"shader_parameter/radial_blur_strength",
		minf(prompt_blur_strength, maximum_blur_strength),
		blur_release_duration
	)
	_blur_tween.tween_property(
		_dimmer_material,
		"shader_parameter/blur_fade_intensity",
		minf(prompt_blur_fade_intensity, maximum_blur_fade_intensity),
		blur_release_duration
	)

	_prompt_delay_tween = create_tween()
	_prompt_delay_tween.set_pause_mode(Tween.TWEEN_PAUSE_PROCESS)
	_prompt_delay_tween.set_ignore_time_scale(true)
	_prompt_delay_tween.tween_interval(PROMPT_DELAY)
	_prompt_delay_tween.tween_callback(_show_prompt)


func _input(event: InputEvent) -> void:
	if not _active or _completing:
		return
	if event.is_action_pressed(&"sprint"):
		# Leave the event unhandled so Player.gd sees this same Shift press and
		# its normal sprint movement starts on this input frame.
		_complete_tutorial()


func cancel_tutorial() -> void:
	if _active and not _completing:
		_bass_drop_player.stop()
		_complete_tutorial()


func _show_prompt() -> void:
	if not _active or _completing:
		return

	_prompt_tween = create_tween()
	_prompt_tween.set_pause_mode(Tween.TWEEN_PAUSE_PROCESS)
	_prompt_tween.set_ignore_time_scale(true)
	_prompt_tween.set_trans(Tween.TRANS_SINE)
	_prompt_tween.set_ease(Tween.EASE_OUT)
	_prompt_tween.set_parallel(true)
	_prompt_tween.tween_property(_prompt_row, "modulate:a", 1.0, PROMPT_FADE_DURATION)
	_prompt_tween.tween_property(
		_prompt_row,
		"offset_top",
		_prompt_top_offset,
		PROMPT_FADE_DURATION
	)
	_prompt_tween.tween_property(
		_prompt_row,
		"offset_bottom",
		_prompt_bottom_offset,
		PROMPT_FADE_DURATION
	)


func _complete_tutorial() -> void:
	_completing = true
	_active = false
	_kill_tween(_cinematic_tween)
	_kill_tween(_prompt_delay_tween)
	_kill_tween(_prompt_tween)
	_kill_tween(_blur_tween)

	_completion_tween = create_tween()
	_completion_tween.set_pause_mode(Tween.TWEEN_PAUSE_PROCESS)
	_completion_tween.set_ignore_time_scale(true)
	_completion_tween.set_trans(Tween.TRANS_SINE)
	_completion_tween.set_ease(Tween.EASE_IN_OUT)
	_completion_tween.set_parallel(true)
	_completion_tween.tween_method(
		_set_gameplay_time_scale,
		Engine.time_scale,
		_original_time_scale,
		effect_fade_out_duration
	)
	_completion_tween.tween_property(
		_dimmer_material,
		"shader_parameter/darkness_opacity",
		0.0,
		effect_fade_out_duration
	)
	_completion_tween.tween_property(
		_dimmer_material,
		"shader_parameter/vignette_intensity",
		0.0,
		effect_fade_out_duration
	)
	_completion_tween.tween_property(
		_dimmer_material,
		"shader_parameter/radial_blur_strength",
		0.0,
		effect_fade_out_duration
	)
	_completion_tween.tween_property(
		_dimmer_material,
		"shader_parameter/blur_fade_intensity",
		0.0,
		effect_fade_out_duration
	)
	_completion_tween.tween_property(_prompt_row, "modulate:a", 0.0, effect_fade_out_duration)
	_completion_tween.set_parallel(false)
	_completion_tween.tween_callback(_finish_tutorial)


func _set_gameplay_time_scale(value: float) -> void:
	Engine.time_scale = value


func _finish_tutorial() -> void:
	Engine.time_scale = _original_time_scale
	_owns_time_scale = false
	_dimmer_material.set_shader_parameter("darkness_opacity", 0.0)
	_dimmer_material.set_shader_parameter("vignette_intensity", 0.0)
	_dimmer_material.set_shader_parameter("radial_blur_strength", 0.0)
	_dimmer_material.set_shader_parameter("blur_fade_intensity", 0.0)
	_visual_root.visible = false
	_completing = false


func _kill_tween(tween: Tween) -> void:
	if tween != null and tween.is_running():
		tween.kill()


func _exit_tree() -> void:
	if _owns_time_scale:
		Engine.time_scale = _original_time_scale
		_owns_time_scale = false
	if is_instance_valid(_bass_drop_player):
		_bass_drop_player.stop()
