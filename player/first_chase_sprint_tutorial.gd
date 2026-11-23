extends CanvasLayer

enum TutorialState {
	IDLE,
	SPRINT_CINEMATIC,
	SPRINT_WAITING,
	SPRINT_MONITORING,
	SPRINT_CONFIRMED,
	SPRINT_TRANSITION,
	LOOK_BACK_CINEMATIC,
	LOOK_BACK_WAITING,
	LOOK_BACK_CONFIRMED,
	COMPLETED,
	CANCELLED,
}

const PROMPT_DELAY: float = 0.12
const PROMPT_FADE_DURATION: float = 0.38
const PROMPT_SLIDE_DISTANCE: float = 9.0
const BLUR_ATTACK_DURATION: float = 0.20

@export_group("Sequence Timing")
@export_range(0.1, 1.0, 0.01) var cinematic_time_scale: float = 0.30
@export_range(0.5, 10.0, 0.25) var input_response_window_seconds: float = 4.0
@export_range(1.0, 15.0, 0.25) var cinematic_watchdog_seconds: float = 5.5
@export_range(0.1, 2.0, 0.05) var normal_sprint_interval_seconds: float = 0.8
@export_range(0.1, 2.0, 0.05) var cinematic_transition_duration: float = 0.65
@export_range(0.1, 2.0, 0.05) var effect_fade_out_duration: float = 0.48
@export_range(60.0, 180.0, 1.0) var look_back_confirmation_angle_degrees: float = 145.0

@export_group("Shared Cinematic Effects")
@export_range(0.0, 0.75, 0.01) var maximum_darkness_opacity: float = 0.50
@export_range(0.0, 0.7, 0.01) var sprint_vignette_intensity: float = 0.25
@export_range(0.0, 0.7, 0.01) var look_back_vignette_intensity: float = 0.30
@export_range(0.3, 1.0, 0.01) var vignette_radius: float = 0.58
@export_range(0.1, 0.8, 0.01) var vignette_feather: float = 0.42
@export_range(0.0, 0.5, 0.01) var blur_center_sharpness: float = 0.22
@export_range(0.5, 2.5, 0.05) var peripheral_blur_falloff: float = 1.25
@export var blur_focal_point: Vector2 = Vector2(0.5, 0.5)

@export_group("Sprint Cinematic Blur")
@export_range(0.0, 0.4, 0.005) var sprint_peak_blur_strength: float = 0.28
@export_range(0.0, 0.4, 0.005) var sprint_prompt_blur_strength: float = 0.18
@export_range(0.0, 1.0, 0.01) var sprint_peak_blur_mix: float = 0.98
@export_range(0.0, 1.0, 0.01) var sprint_prompt_blur_mix: float = 0.88

@export_group("Look-Back Cinematic Blur")
@export_range(0.0, 0.4, 0.005) var look_back_peak_blur_strength: float = 0.31
@export_range(0.0, 0.4, 0.005) var look_back_prompt_blur_strength: float = 0.21
@export_range(0.0, 1.0, 0.01) var look_back_peak_blur_mix: float = 0.99
@export_range(0.0, 1.0, 0.01) var look_back_prompt_blur_mix: float = 0.91

@export_group("Tutorial Audio")
@export_range(-30.0, 0.0, 0.5) var bass_drop_volume_db: float = -10.0

@onready var _player: Node = get_parent()
@onready var _visual_root: Control = $VisualRoot
@onready var _dimmer: ColorRect = $VisualRoot/Dimmer
@onready var _prompt_row: VBoxContainer = $VisualRoot/PromptRow
@onready var _instruction_label: Label = $VisualRoot/PromptRow/InstructionRow/Press
@onready var _keycap: PanelContainer = $VisualRoot/PromptRow/InstructionRow/ShiftKeycap
@onready var _key_label: Label = $VisualRoot/PromptRow/InstructionRow/ShiftKeycap/Shift
@onready var _action_label: Label = $VisualRoot/PromptRow/ToRun
@onready var _countdown_bar: ProgressBar = $VisualRoot/PromptRow/Countdown
@onready var _dimmer_material: ShaderMaterial = _dimmer.material as ShaderMaterial
@onready var _bass_drop_player: AudioStreamPlayer = $BassDropSound

var _state: TutorialState = TutorialState.IDLE
var _has_activated: bool = false
var _bass_drop_played: bool = false
var _sprint_confirmed: bool = false
var _owns_time_scale: bool = false
var _time_scale_before_cinematic: float = 1.0
var _cleanup_next_state: TutorialState = TutorialState.IDLE
var _transition_serial: int = 0
var _prompt_top_offset: float = 0.0
var _prompt_bottom_offset: float = 0.0

var _sprint_response_timer: Timer
var _sprint_watchdog_timer: Timer
var _look_back_response_timer: Timer
var _look_back_watchdog_timer: Timer
var _sprint_interval_timer: Timer

var _cinematic_tween: Tween
var _blur_tween: Tween
var _prompt_delay_tween: Tween
var _prompt_tween: Tween
var _cleanup_tween: Tween


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_prompt_top_offset = _prompt_row.offset_top
	_prompt_bottom_offset = _prompt_row.offset_bottom
	_create_timers()
	_set_shader_defaults()
	_countdown_bar.visible = false
	_countdown_bar.value = 1.0
	_bass_drop_player.volume_db = bass_drop_volume_db

	if _player.has_signal(&"sprint_state_changed"):
		_player.connect(&"sprint_state_changed", _on_sprint_state_changed)


func activate() -> void:
	if _has_activated or _state != TutorialState.IDLE:
		return

	_has_activated = true
	_sprint_confirmed = false
	if not _bass_drop_played:
		_bass_drop_played = true
		_bass_drop_player.play()
	_begin_cinematic(false)


func _create_timers() -> void:
	_sprint_response_timer = _make_real_time_timer(_on_sprint_response_timeout)
	_sprint_watchdog_timer = _make_real_time_timer(_on_sprint_watchdog_timeout)
	_look_back_response_timer = _make_real_time_timer(_on_look_back_response_timeout)
	_look_back_watchdog_timer = _make_real_time_timer(_on_look_back_watchdog_timeout)
	_sprint_interval_timer = _make_real_time_timer(_on_sprint_interval_timeout)


func _make_real_time_timer(timeout_callback: Callable) -> Timer:
	var timer := Timer.new()
	timer.one_shot = true
	timer.ignore_time_scale = true
	timer.process_mode = Node.PROCESS_MODE_ALWAYS
	timer.timeout.connect(timeout_callback)
	add_child(timer)
	return timer


func _begin_cinematic(is_look_back: bool) -> void:
	if is_look_back:
		if _state != TutorialState.SPRINT_TRANSITION or not _is_player_sprinting():
			return
	elif _state != TutorialState.IDLE:
		return

	_stop_all_timers()
	_kill_tween(_cinematic_tween)
	_kill_tween(_blur_tween)
	_kill_tween(_prompt_delay_tween)
	_kill_tween(_prompt_tween)
	_kill_tween(_cleanup_tween)

	_transition_serial += 1
	var transition_token: int = _transition_serial
	_time_scale_before_cinematic = Engine.time_scale
	_owns_time_scale = true
	_state = TutorialState.LOOK_BACK_CINEMATIC if is_look_back else TutorialState.SPRINT_CINEMATIC
	_visual_root.visible = true
	_countdown_bar.visible = false
	_countdown_bar.value = 1.0
	_prompt_row.modulate.a = 0.0
	_prompt_row.offset_top = _prompt_top_offset + PROMPT_SLIDE_DISTANCE
	_prompt_row.offset_bottom = _prompt_bottom_offset + PROMPT_SLIDE_DISTANCE
	_set_prompt_content(is_look_back)
	_set_shader_defaults()

	var vignette_target: float = (
		look_back_vignette_intensity if is_look_back else sprint_vignette_intensity
	)
	var peak_blur: float = (
		look_back_peak_blur_strength if is_look_back else sprint_peak_blur_strength
	)
	var held_blur: float = (
		look_back_prompt_blur_strength if is_look_back else sprint_prompt_blur_strength
	)
	var peak_mix: float = look_back_peak_blur_mix if is_look_back else sprint_peak_blur_mix
	var held_mix: float = look_back_prompt_blur_mix if is_look_back else sprint_prompt_blur_mix

	_sprint_watchdog_timer.stop()
	_look_back_watchdog_timer.stop()
	if is_look_back:
		_look_back_watchdog_timer.start(cinematic_watchdog_seconds)
	else:
		_sprint_watchdog_timer.start(cinematic_watchdog_seconds)

	_cinematic_tween = create_tween()
	_cinematic_tween.set_pause_mode(Tween.TWEEN_PAUSE_PROCESS)
	_cinematic_tween.set_ignore_time_scale(true)
	_cinematic_tween.set_trans(Tween.TRANS_SINE)
	_cinematic_tween.set_ease(Tween.EASE_OUT)
	_cinematic_tween.set_parallel(true)
	_cinematic_tween.tween_method(
		_set_gameplay_time_scale,
		Engine.time_scale,
		cinematic_time_scale,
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
		vignette_target,
		cinematic_transition_duration
	)

	_blur_tween = create_tween()
	_blur_tween.set_pause_mode(Tween.TWEEN_PAUSE_PROCESS)
	_blur_tween.set_ignore_time_scale(true)
	_blur_tween.set_trans(Tween.TRANS_SINE)
	_blur_tween.set_ease(Tween.EASE_OUT)
	_blur_tween.tween_method(
		_set_blur_envelope,
		Vector2.ZERO,
		Vector2(peak_blur, peak_mix),
		BLUR_ATTACK_DURATION
	)
	_blur_tween.tween_method(
		_set_blur_envelope,
		Vector2(peak_blur, peak_mix),
		Vector2(held_blur, held_mix),
		maxf(cinematic_transition_duration - BLUR_ATTACK_DURATION, 0.05)
	)

	_prompt_delay_tween = create_tween()
	_prompt_delay_tween.set_pause_mode(Tween.TWEEN_PAUSE_PROCESS)
	_prompt_delay_tween.set_ignore_time_scale(true)
	_prompt_delay_tween.tween_interval(PROMPT_DELAY)
	_prompt_delay_tween.tween_callback(
		Callable(self, "_show_prompt").bind(transition_token)
	)


func _set_prompt_content(is_look_back: bool) -> void:
	_instruction_label.text = "HOLD"
	_key_label.text = "ALT" if is_look_back else "SHIFT"
	_action_label.text = "TO LOOK BACK" if is_look_back else "SPRINT"
	_keycap.custom_minimum_size.x = 64.0 if not is_look_back else 52.0


func _show_prompt(transition_token: int) -> void:
	if transition_token != _transition_serial:
		return
	if _state not in [
		TutorialState.SPRINT_CINEMATIC,
		TutorialState.LOOK_BACK_CINEMATIC,
	]:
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
	_prompt_tween.set_parallel(false)
	_prompt_tween.tween_callback(
		Callable(self, "_on_prompt_fully_visible").bind(transition_token)
	)


func _on_prompt_fully_visible(transition_token: int) -> void:
	if transition_token != _transition_serial:
		return

	if _state == TutorialState.SPRINT_CINEMATIC:
		_state = TutorialState.SPRINT_WAITING
		_countdown_bar.value = 1.0
		_countdown_bar.visible = true
		_sprint_response_timer.start(input_response_window_seconds)
	elif _state == TutorialState.LOOK_BACK_CINEMATIC:
		_state = TutorialState.LOOK_BACK_WAITING
		_countdown_bar.value = 1.0
		_countdown_bar.visible = true
		_look_back_response_timer.start(input_response_window_seconds)


func _process(_delta: float) -> void:
	match _state:
		TutorialState.SPRINT_CINEMATIC, TutorialState.SPRINT_WAITING, TutorialState.SPRINT_MONITORING:
			if _is_player_sprinting():
				_on_sprint_confirmed()
		TutorialState.SPRINT_TRANSITION:
			_update_sprint_interval()
		TutorialState.LOOK_BACK_CINEMATIC, TutorialState.LOOK_BACK_WAITING:
			if _is_player_looking_back():
				_on_look_back_confirmed()

	_update_countdown()


func _on_sprint_state_changed(is_active: bool) -> void:
	if is_active:
		if _state in [
			TutorialState.SPRINT_CINEMATIC,
			TutorialState.SPRINT_WAITING,
			TutorialState.SPRINT_MONITORING,
		]:
			_on_sprint_confirmed()
	elif _state == TutorialState.SPRINT_TRANSITION:
		_sprint_interval_timer.stop()


func _on_sprint_confirmed() -> void:
	if _sprint_confirmed:
		return
	if _state not in [
		TutorialState.SPRINT_CINEMATIC,
		TutorialState.SPRINT_WAITING,
		TutorialState.SPRINT_MONITORING,
	]:
		return

	_sprint_confirmed = true
	_sprint_response_timer.stop()
	_sprint_watchdog_timer.stop()
	_countdown_bar.visible = false

	if _state == TutorialState.SPRINT_MONITORING:
		if _is_tween_running(_cleanup_tween):
			_state = TutorialState.SPRINT_CONFIRMED
			_cleanup_next_state = TutorialState.SPRINT_TRANSITION
		else:
			_state = TutorialState.SPRINT_TRANSITION
			_update_sprint_interval()
		return

	_state = TutorialState.SPRINT_CONFIRMED
	_begin_cleanup(TutorialState.SPRINT_TRANSITION)


func _update_sprint_interval() -> void:
	if not _is_player_sprinting():
		_sprint_interval_timer.stop()
	elif _sprint_interval_timer.is_stopped():
		_sprint_interval_timer.start(normal_sprint_interval_seconds)


func _on_sprint_interval_timeout() -> void:
	if _state == TutorialState.SPRINT_TRANSITION and _is_player_sprinting():
		_begin_cinematic(true)


func _on_look_back_confirmed() -> void:
	if _state not in [
		TutorialState.LOOK_BACK_CINEMATIC,
		TutorialState.LOOK_BACK_WAITING,
	]:
		return

	_state = TutorialState.LOOK_BACK_CONFIRMED
	_look_back_response_timer.stop()
	_look_back_watchdog_timer.stop()
	_countdown_bar.visible = false
	_begin_cleanup(TutorialState.COMPLETED)


func _is_player_sprinting() -> bool:
	return (
		is_instance_valid(_player)
		and _player.has_method(&"is_sprinting_active")
		and bool(_player.call(&"is_sprinting_active"))
	)


func _is_player_looking_back() -> bool:
	return (
		is_instance_valid(_player)
		and _player.has_method(&"is_looking_behind_active")
		and bool(
			_player.call(
				&"is_looking_behind_active",
				look_back_confirmation_angle_degrees
			)
		)
	)


func _update_countdown() -> void:
	var active_timer: Timer
	if _state == TutorialState.SPRINT_WAITING:
		active_timer = _sprint_response_timer
	elif _state == TutorialState.LOOK_BACK_WAITING:
		active_timer = _look_back_response_timer

	if active_timer != null and not active_timer.is_stopped():
		_countdown_bar.value = clampf(
			active_timer.time_left / input_response_window_seconds,
			0.0,
			1.0
		)


func _on_sprint_response_timeout() -> void:
	if _state == TutorialState.SPRINT_WAITING:
		_begin_cleanup(TutorialState.SPRINT_MONITORING)


func _on_sprint_watchdog_timeout() -> void:
	if _state in [TutorialState.SPRINT_CINEMATIC, TutorialState.SPRINT_WAITING]:
		_begin_cleanup(TutorialState.SPRINT_MONITORING)


func _on_look_back_response_timeout() -> void:
	if _state == TutorialState.LOOK_BACK_WAITING:
		_state = TutorialState.LOOK_BACK_CONFIRMED
		_begin_cleanup(TutorialState.COMPLETED)


func _on_look_back_watchdog_timeout() -> void:
	if _state in [TutorialState.LOOK_BACK_CINEMATIC, TutorialState.LOOK_BACK_WAITING]:
		_state = TutorialState.LOOK_BACK_CONFIRMED
		_begin_cleanup(TutorialState.COMPLETED)


func _begin_cleanup(next_state: TutorialState) -> void:
	_stop_all_timers()
	_kill_tween(_cinematic_tween)
	_kill_tween(_blur_tween)
	_kill_tween(_prompt_delay_tween)
	_kill_tween(_prompt_tween)
	_kill_tween(_cleanup_tween)
	_countdown_bar.visible = false
	_cleanup_next_state = next_state

	if next_state == TutorialState.SPRINT_TRANSITION:
		_state = TutorialState.SPRINT_CONFIRMED
	elif next_state == TutorialState.SPRINT_MONITORING:
		_state = TutorialState.SPRINT_MONITORING
	else:
		_state = TutorialState.LOOK_BACK_CONFIRMED

	var cleanup_token: int = _transition_serial
	_cleanup_tween = create_tween()
	_cleanup_tween.set_pause_mode(Tween.TWEEN_PAUSE_PROCESS)
	_cleanup_tween.set_ignore_time_scale(true)
	_cleanup_tween.set_trans(Tween.TRANS_SINE)
	_cleanup_tween.set_ease(Tween.EASE_IN_OUT)
	_cleanup_tween.set_parallel(true)

	if _owns_time_scale:
		_cleanup_tween.tween_method(
			_set_gameplay_time_scale,
			Engine.time_scale,
			_time_scale_before_cinematic,
			effect_fade_out_duration
		)
	_cleanup_tween.tween_property(
		_dimmer_material,
		"shader_parameter/darkness_opacity",
		0.0,
		effect_fade_out_duration
	)
	_cleanup_tween.tween_property(
		_dimmer_material,
		"shader_parameter/vignette_intensity",
		0.0,
		effect_fade_out_duration
	)
	_cleanup_tween.tween_method(
		_set_blur_envelope,
		Vector2(
			float(_dimmer_material.get_shader_parameter("radial_blur_strength")),
			float(_dimmer_material.get_shader_parameter("blur_fade_intensity"))
		),
		Vector2.ZERO,
		effect_fade_out_duration
	)
	_cleanup_tween.tween_property(_prompt_row, "modulate:a", 0.0, effect_fade_out_duration)
	_cleanup_tween.set_parallel(false)
	_cleanup_tween.tween_callback(
		Callable(self, "_finish_cleanup").bind(cleanup_token)
	)


func _finish_cleanup(cleanup_token: int) -> void:
	if cleanup_token != _transition_serial:
		return

	_owns_time_scale = false
	_set_shader_defaults()
	_countdown_bar.visible = false
	_visual_root.visible = false

	match _cleanup_next_state:
		TutorialState.SPRINT_TRANSITION:
			_state = TutorialState.SPRINT_TRANSITION
			_update_sprint_interval()
		TutorialState.SPRINT_MONITORING:
			_state = TutorialState.SPRINT_MONITORING
			if _is_player_sprinting():
				_sprint_confirmed = true
				_state = TutorialState.SPRINT_TRANSITION
				_update_sprint_interval()
		TutorialState.COMPLETED:
			_state = TutorialState.COMPLETED
		_:
			_state = _cleanup_next_state


func _set_gameplay_time_scale(value: float) -> void:
	Engine.time_scale = value


func _set_blur_envelope(value: Vector2) -> void:
	_dimmer_material.set_shader_parameter("radial_blur_strength", value.x)
	_dimmer_material.set_shader_parameter("blur_fade_intensity", value.y)


func _set_shader_defaults() -> void:
	_dimmer_material.set_shader_parameter("darkness_opacity", 0.0)
	_dimmer_material.set_shader_parameter("vignette_intensity", 0.0)
	_dimmer_material.set_shader_parameter("vignette_radius", vignette_radius)
	_dimmer_material.set_shader_parameter("vignette_feather", vignette_feather)
	_dimmer_material.set_shader_parameter("radial_blur_strength", 0.0)
	_dimmer_material.set_shader_parameter("center_sharpness", blur_center_sharpness)
	_dimmer_material.set_shader_parameter("peripheral_blur_falloff", peripheral_blur_falloff)
	_dimmer_material.set_shader_parameter("blur_fade_intensity", 0.0)
	_dimmer_material.set_shader_parameter(
		"focal_point",
		Vector2(clampf(blur_focal_point.x, 0.0, 1.0), clampf(blur_focal_point.y, 0.0, 1.0))
	)


func _stop_all_timers() -> void:
	for timer in [
		_sprint_response_timer,
		_sprint_watchdog_timer,
		_look_back_response_timer,
		_look_back_watchdog_timer,
		_sprint_interval_timer,
	]:
		if timer != null:
			timer.stop()


func _kill_tween(tween: Tween) -> void:
	if tween != null and tween.is_running():
		tween.kill()


func _is_tween_running(tween: Tween) -> bool:
	return tween != null and tween.is_running()


func cancel_tutorial() -> void:
	if _state in [TutorialState.IDLE, TutorialState.COMPLETED, TutorialState.CANCELLED]:
		return
	_cancel_sequence()


func _cancel_sequence() -> void:
	_transition_serial += 1
	_stop_all_timers()
	_kill_tween(_cinematic_tween)
	_kill_tween(_blur_tween)
	_kill_tween(_prompt_delay_tween)
	_kill_tween(_prompt_tween)
	_kill_tween(_cleanup_tween)
	if _owns_time_scale:
		Engine.time_scale = _time_scale_before_cinematic
		_owns_time_scale = false
	_bass_drop_player.stop()
	_set_shader_defaults()
	_countdown_bar.visible = false
	_visual_root.visible = false
	_state = TutorialState.CANCELLED


func _exit_tree() -> void:
	_transition_serial += 1
	_stop_all_timers()
	_kill_tween(_cinematic_tween)
	_kill_tween(_blur_tween)
	_kill_tween(_prompt_delay_tween)
	_kill_tween(_prompt_tween)
	_kill_tween(_cleanup_tween)
	if _owns_time_scale:
		Engine.time_scale = _time_scale_before_cinematic
		_owns_time_scale = false
	if is_instance_valid(_bass_drop_player):
		_bass_drop_player.stop()
	if is_instance_valid(_dimmer_material):
		_set_shader_defaults()
