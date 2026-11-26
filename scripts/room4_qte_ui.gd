extends CanvasLayer

## Room 4 QTE overlay — timing-based meter for fuse repair AND segment bar for
## the separate hallway door-blocker QTE.
## Visual style: high-contrast survival horror — dark obsidian panel, crimson
## pulsing target zone, bright sweeping needle, BulletinV1 typography, tactile
## shockwave sparks, kinetic hit/miss feedback and audio.

# ── Onready refs — fuse meter ───────────────────────────────────────────────
@onready var _screen_flash: ColorRect       = $ScreenFlash
@onready var _root_container: Control       = $RootContainer
@onready var _outer_panel: Panel            = $RootContainer/OuterPanel
@onready var _meter_header: HBoxContainer   = $RootContainer/OuterPanel/VBox/MeterHeader
@onready var _meter_prompt_label: Label     = $RootContainer/OuterPanel/VBox/MeterHeader/MeterPromptLabel
@onready var _hit_pips_row: HBoxContainer   = $RootContainer/OuterPanel/VBox/MeterHeader/HitPips
@onready var _hits_label: Label             = $RootContainer/OuterPanel/VBox/MeterHeader/HitsLabel
@onready var _meter_panel: Panel            = $RootContainer/OuterPanel/VBox/MeterPanel
@onready var _track_area: Control           = $RootContainer/OuterPanel/VBox/MeterPanel/TrackArea
@onready var _target_ghost: ColorRect       = $RootContainer/OuterPanel/VBox/MeterPanel/TrackArea/TargetGhost
@onready var _target_glow: ColorRect        = $RootContainer/OuterPanel/VBox/MeterPanel/TrackArea/TargetGlow
@onready var _target_zone: ColorRect        = $RootContainer/OuterPanel/VBox/MeterPanel/TrackArea/TargetZone
@onready var _track_flash: ColorRect        = $RootContainer/OuterPanel/VBox/MeterPanel/TrackArea/TrackFlash
@onready var _impact_burst: ColorRect       = $RootContainer/OuterPanel/VBox/MeterPanel/TrackArea/ImpactBurst
@onready var _needle: Control               = $RootContainer/OuterPanel/VBox/MeterPanel/TrackArea/Needle
@onready var _needle_glow: ColorRect        = $RootContainer/OuterPanel/VBox/MeterPanel/TrackArea/Needle/NeedleGlow
@onready var _needle_core: ColorRect        = $RootContainer/OuterPanel/VBox/MeterPanel/TrackArea/Needle/Core

# ── Onready refs — door blocker & feedback ─────────────────────────────────
@onready var _instruction: Label            = $RootContainer/OuterPanel/VBox/InstructionLabel
@onready var _progress_row: HBoxContainer   = $RootContainer/OuterPanel/VBox/ProgressRow
@onready var _feedback_slot: Control        = $RootContainer/OuterPanel/VBox/FeedbackSlot
@onready var _feedback: Label               = $RootContainer/OuterPanel/VBox/FeedbackSlot/FeedbackLabel
@onready var _failure_display: VBoxContainer = $RootContainer/OuterPanel/VBox/FailureDisplay
@onready var _fail_title_label: Label       = $RootContainer/OuterPanel/VBox/FailureDisplay/FailTitleLabel
@onready var _fail_sub_label: Label         = $RootContainer/OuterPanel/VBox/FailureDisplay/FailSubLabel

# ── Audio ───────────────────────────────────────────────────────────────────
@onready var _hit_sound: AudioStreamPlayer     = $HitSound
@onready var _success_sound: AudioStreamPlayer = $SuccessSound
@onready var _fail_sound: AudioStreamPlayer    = $FailSound

# ── Constants ───────────────────────────────────────────────────────────────
const _SEGMENT_COUNT: int           = 20
const _TRACK_FALLBACK_WIDTH: float  = 386.0
const _TRACK_FALLBACK_HEIGHT: float = 28.0
const _NEEDLE_WIDTH: float          = 8.0

const COLOR_DIM            := Color(0.14, 0.14, 0.14, 0.9)
const COLOR_FILL           := Color(0.78, 0.78, 0.76, 1.0)
const COLOR_PIP_OFF        := Color(0.18, 0.10, 0.10, 0.92)
const COLOR_PIP_ON         := Color(0.30, 0.95, 0.50, 1.0)
const COLOR_PIP_FLASH      := Color(0.95, 1.00, 0.95, 1.0)
const COLOR_HITS_NORMAL    := Color(0.92, 0.24, 0.24, 1.0)
const COLOR_HITS_HIT       := Color(0.35, 1.00, 0.58, 1.0)
const COLOR_HITS_MISS      := Color(1.00, 0.30, 0.20, 1.0)
const COLOR_SUCCESS        := Color(0.35, 1.00, 0.58, 1.0)
const COLOR_SUCCESS_FINAL  := Color(0.60, 1.00, 0.72, 1.0)
const COLOR_FAIL           := Color(0.95, 0.20, 0.20, 1.0)
const COLOR_TARGET_RED     := Color(0.86, 0.10, 0.10, 0.95)
const COLOR_TARGET_EXTREME := Color(1.00, 0.12, 0.12, 0.98)
const COLOR_NEEDLE_IDLE    := Color(1.00, 0.98, 0.92, 1.0)
const COLOR_NEEDLE_ACTIVE  := Color(1.00, 0.95, 0.65, 1.0)
const COLOR_NEEDLE_HIT     := Color(0.45, 1.00, 0.62, 1.0)
const COLOR_NEEDLE_MISS    := Color(1.00, 0.22, 0.16, 1.0)
const COLOR_BORDER_IDLE    := Color(0.76, 0.10, 0.10, 0.88)
const COLOR_SHADOW_IDLE    := Color(0.78, 0.06, 0.06, 0.45)

const COLOR_PROMPT_NORMAL  := Color(0.92, 0.90, 0.86, 1.0)
const COLOR_PROMPT_HARD    := Color(1.00, 0.68, 0.26, 1.0)
const COLOR_PROMPT_EXTREME := Color(1.00, 0.28, 0.28, 1.0)

# ── State ────────────────────────────────────────────────────────────────────
var _segments: Array[ColorRect] = []
var _hit_pips: Array[ColorRect] = []
var _panel_style: StyleBoxFlat

var _shake_tween: Tween
var _panel_shake_tween: Tween
var _panel_punch_tween: Tween
var _fade_tween: Tween
var _feedback_tween: Tween
var _target_move_tween: Tween
var _target_ghost_tween: Tween
var _flash_tween: Tween
var _burst_tween: Tween
var _hits_pulse_tween: Tween
var _target_pulse_tween: Tween
var _glow_pulse_tween: Tween
var _needle_tween: Tween
var _screen_flash_tween: Tween
var _border_tween: Tween
var _fail_slam_tween: Tween
var _fail_pulse_tween: Tween
var _pip_tweens: Array[Tween] = []

var _feedback_seq: int         = 0
var _target_center_norm: float = 0.5
var _target_width_norm: float  = 0.16
var _indicator_norm: float     = 0.0
var _pulse_period: float       = 0.36
var _is_over_target: bool      = false


func _ready() -> void:
	# Procedural segment bar for hallway door-blocker QTE.
	for _i in range(_SEGMENT_COUNT):
		var seg := ColorRect.new()
		seg.custom_minimum_size = Vector2(12.0, 8.0)
		seg.color = COLOR_DIM
		_progress_row.add_child(seg)
		_segments.append(seg)

	# Duplicate panel StyleBoxFlat so border/glow tweens never mutate shared resources.
	var base_style := _outer_panel.get_theme_stylebox(&"panel") as StyleBoxFlat
	if base_style != null:
		_panel_style = base_style.duplicate() as StyleBoxFlat
		_outer_panel.add_theme_stylebox_override(&"panel", _panel_style)

	_track_area.resized.connect(_sync_meter_geometry)
	_root_container.modulate.a   = 0.0
	_root_container.visible      = true
	_root_container.pivot_offset = _root_container.size * 0.5
	_outer_panel.pivot_offset    = _outer_panel.size * 0.5
	_feedback.modulate.a         = 0.0
	_feedback.position.x         = 0.0
	_failure_display.visible     = false
	_hits_label.pivot_offset     = _hits_label.size * 0.5
	layer = 10


# ── Fuse Timing Meter API ────────────────────────────────────────────────────

## Display the horizontal timing meter for the fuse repair QTE.
func show_fuse_meter(
	hits: int,
	required_hits: int,
	target_center: float,
	target_width: float,
	indicator_pos: float,
	prompt_text: String = "LEFT CLICK ON RED",
	tier_index: int = 1
) -> void:
	_failure_display.visible = false
	_feedback_slot.visible   = true
	_meter_header.visible    = true
	_meter_panel.visible     = true
	_instruction.visible     = false
	_progress_row.visible    = false

	_apply_tier_visuals(prompt_text, tier_index)
	_rebuild_hit_pips(required_hits)
	_set_hits_text(hits, required_hits)
	_reset_panel_border()

	_feedback_seq += 1
	_feedback.modulate.a = 0.0
	_feedback.position.x = 0.0
	_target_ghost.modulate.a = 0.0
	_impact_burst.modulate.a = 0.0

	_target_center_norm = clampf(target_center, 0.0, 1.0)
	_target_width_norm  = clampf(target_width, 0.04, 0.5)
	_indicator_norm     = clampf(indicator_pos, 0.0, 1.0)
	_is_over_target     = false

	_apply_target_layout(false)
	set_meter_indicator(_indicator_norm)
	_start_target_pulse()
	_fade_in(true)


## Update only the needle/indicator horizontal position (normalized 0.0–1.0)
## and flare the needle subtly while crossing inside the target zone.
func set_meter_indicator(norm_pos: float) -> void:
	_indicator_norm = clampf(norm_pos, 0.0, 1.0)
	if not is_instance_valid(_track_area) or not is_instance_valid(_needle):
		return
	var track_w: float = _get_track_width()
	var track_h: float = _get_track_height()
	var max_x: float   = maxf(0.0, track_w - _NEEDLE_WIDTH)
	_needle.position.x = clampf(_indicator_norm * track_w - (_NEEDLE_WIDTH * 0.5), 0.0, max_x)
	_needle.size.y     = track_h

	# Live overlap highlight: crisp hot-gold needle + bright halo when aligned.
	var over_now: bool = absf(_indicator_norm - _target_center_norm) <= (_target_width_norm * 0.5)
	if over_now != _is_over_target:
		_is_over_target = over_now
		if _needle_tween == null or not _needle_tween.is_running():
			_needle_core.color = COLOR_NEEDLE_ACTIVE if over_now else COLOR_NEEDLE_IDLE
		_needle_glow.color = Color(1.0, 0.88, 0.55, 0.72) if over_now else Color(1.0, 0.95, 0.80, 0.28)


## Reposition/resize the red target zone while leaving a ghost afterimage behind.
func update_target_zone(target_center: float, target_width: float, animate: bool = true) -> void:
	_spawn_target_ghost()
	_target_center_norm = clampf(target_center, 0.0, 1.0)
	_target_width_norm  = clampf(target_width, 0.04, 0.5)
	_apply_target_layout(animate)


## Visual feedback when the player hits the red target zone.
func on_meter_hit(
	hits: int,
	required_hits: int,
	next_target_center: float,
	target_width: float,
	next_prompt_text: String = "",
	next_tier_index: int = 1
) -> void:
	var is_final_hit: bool = hits >= required_hits
	var hit_x: float = _indicator_norm * _get_track_width()

	_set_hits_text(hits, required_hits)
	if is_final_hit:
		_cascade_all_pips()
	else:
		_pop_hit_pip(hits - 1)

	var intensity: float = float(clampi(hits, 1, 3))
	_pulse_hits_label(COLOR_SUCCESS_FINAL if is_final_hit else COLOR_HITS_HIT)
	_punch_panel(1.04 + 0.015 * intensity)
	_spawn_impact_burst(hit_x, COLOR_SUCCESS_FINAL if is_final_hit else Color(0.55, 1.00, 0.75, 1.0), 170.0 if is_final_hit else 120.0, 0.28 if is_final_hit else 0.22)
	_flash_track(Color(0.45, 1.00, 0.65, 1.0), 0.78 if is_final_hit else 0.62)
	_flash_needle_color(COLOR_NEEDLE_HIT, 0.30)
	_screen_flash_vignette(Color(0.22, 0.92, 0.42, 1.0), 0.20 if is_final_hit else 0.14)
	_panel_border_flash(
		Color(0.45, 1.00, 0.62, 1.0),
		Color(0.30, 0.95, 0.52, 0.75),
		0.46 if is_final_hit else 0.34
	)

	# Keep hit sound rising in pitch; on final hit only play fallback click if no custom SuccessSound is assigned.
	if not is_final_hit or _success_sound.stream == null:
		_play_hit_sound(1.0 + 0.08 * float(maxi(0, hits - 1)))

	var callout: String
	if is_final_hit:
		callout = "FUSE FIXED!"
	elif hits == 1:
		callout = "LOCKED IN! · 1/3"
	else:
		callout = "SURGING! · %d/%d" % [hits, required_hits]
	_show_status_feedback(
		callout,
		COLOR_SUCCESS_FINAL if is_final_hit else COLOR_SUCCESS,
		0.72 if is_final_hit else 0.58,
		1.42 if is_final_hit else 1.28
	)

	if not is_final_hit:
		if not next_prompt_text.is_empty():
			_apply_tier_visuals(next_prompt_text, next_tier_index)
		update_target_zone(next_target_center, target_width, true)


## Visual feedback when the player misses — short-circuit recoil, flash, and vignette.
func on_meter_miss() -> void:
	var miss_x: float = _indicator_norm * _get_track_width()
	_stop_target_pulse()
	_shatter_lit_pips()
	_pulse_hits_label(COLOR_HITS_MISS)
	_shake_panel_violent()
	_spawn_impact_burst(miss_x, Color(1.0, 0.28, 0.18, 1.0), 140.0, 0.24)
	_flash_track(Color(1.0, 0.22, 0.16, 1.0), 0.85)
	_flash_needle_color(COLOR_NEEDLE_MISS, 0.40)
	_screen_flash_vignette(Color(0.95, 0.06, 0.06, 1.0), 0.26)
	_panel_border_flash(Color(1.0, 0.12, 0.12, 1.0), Color(1.0, 0.06, 0.06, 0.85), 0.45)


## Show the persistent failure message — meter hidden, message stays until retry.
func show_failure_message(line1: String, line2: String) -> void:
	_stop_target_pulse()
	_kill_all_meter_tweens()

	_meter_panel.visible     = false
	_meter_header.visible    = false
	_feedback_slot.visible   = false
	_failure_display.visible = true

	_feedback_seq += 1
	_fail_title_label.text = line1
	_fail_sub_label.text   = line2

	_fail_title_label.pivot_offset = _fail_title_label.size * 0.5
	_fail_title_label.scale        = Vector2(1.34, 1.34)
	_fail_title_label.modulate.a   = 0.0
	_fail_sub_label.modulate.a     = 0.0

	_fail_slam_tween = create_tween().set_parallel(true).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	_fail_slam_tween.tween_property(_fail_title_label, "scale", Vector2.ONE, 0.20)
	_fail_slam_tween.tween_property(_fail_title_label, "modulate:a", 1.0, 0.12)
	_fail_slam_tween.tween_property(_fail_sub_label, "modulate:a", 1.0, 0.22).set_delay(0.08)
	_fail_slam_tween.chain().tween_callback(_start_fail_sub_pulse)


func _start_fail_sub_pulse() -> void:
	if not is_instance_valid(_failure_display) or not _failure_display.visible:
		return
	if _fail_pulse_tween != null and _fail_pulse_tween.is_running():
		_fail_pulse_tween.kill()
	_fail_pulse_tween = create_tween().set_loops()
	_fail_pulse_tween.tween_property(_fail_sub_label, "modulate:a", 0.55, 0.75).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	_fail_pulse_tween.tween_property(_fail_sub_label, "modulate:a", 1.00, 0.75).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)


## Reset the meter UI to a clean initial state (called before a retry).
func reset_meter() -> void:
	_stop_target_pulse()
	_kill_all_meter_tweens()

	_feedback_seq += 1
	_failure_display.visible = false
	_feedback_slot.visible   = true
	_feedback.modulate.a     = 0.0
	_feedback.position.x     = 0.0
	_feedback.scale          = Vector2.ONE

	_indicator_norm          = 0.0
	_is_over_target          = false
	_needle_core.color       = COLOR_NEEDLE_IDLE
	_needle_glow.color       = Color(1.0, 0.95, 0.80, 0.28)
	_track_flash.modulate.a  = 0.0
	_target_ghost.modulate.a = 0.0
	_impact_burst.modulate.a = 0.0
	_target_zone.modulate.a  = 1.0
	_target_glow.modulate.a  = 1.0
	_pulse_period            = 0.36
	_reset_panel_border()

	if is_instance_valid(_needle):
		_needle.position.x = 0.0

	for pip in _hit_pips:
		if is_instance_valid(pip):
			pip.color = COLOR_PIP_OFF
			pip.scale = Vector2.ONE


## Play the success sound effect exactly once.
func play_success_sound() -> void:
	if is_instance_valid(_success_sound) and _success_sound.stream != null:
		_success_sound.play()


## Play the failure sound effect exactly once.
func play_fail_sound() -> void:
	if is_instance_valid(_fail_sound) and _fail_sound.stream != null:
		_fail_sound.play()


# ── Door Blocker QTE API (preserved for room4_door_blocker.gd) ──────────────

## Show the door mashing QTE.
func show_door_qte(instruction: String) -> void:
	_stop_target_pulse()
	_kill_all_meter_tweens()
	_failure_display.visible = false
	_feedback_slot.visible   = true
	_meter_header.visible    = false
	_meter_panel.visible     = false
	_instruction.visible     = true
	_progress_row.visible    = true
	_instruction.text        = instruction
	_reset_panel_border()
	_feedback_seq           += 1
	_feedback.modulate.a     = 0.0
	_feedback.position.x     = 0.0
	set_door_progress(0.0)
	_fade_in(false)


## Update the door mash progress bar (ratio 0.0–1.0).
func set_door_progress(ratio: float) -> void:
	var filled: int = roundi(clampf(ratio, 0.0, 1.0) * _SEGMENT_COUNT)
	for i in range(_SEGMENT_COUNT):
		_segments[i].color = COLOR_FILL if i < filled else COLOR_DIM


## Flash TRY AGAIN! with a horizontal shake — matching existing BatteryMeter style.
## Used by the door-blocker QTE; the fuse QTE uses show_failure_message() instead.
func show_try_again() -> void:
	_feedback_seq += 1
	var seq: int = _feedback_seq
	if _feedback_tween != null and _feedback_tween.is_running():
		_feedback_tween.kill()
	if _shake_tween != null and _shake_tween.is_running():
		_shake_tween.kill()

	_feedback.text = "TRY AGAIN!"
	_feedback.add_theme_color_override("font_color", COLOR_FAIL)
	_feedback.position.x   = 0.0
	_feedback.modulate.a   = 1.0
	_feedback.pivot_offset = _feedback.size * 0.5
	_feedback.scale        = Vector2(1.18, 1.18)

	_shake_tween = create_tween()
	_shake_tween.tween_property(_feedback, "scale",      Vector2.ONE, 0.14).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	_shake_tween.parallel().tween_property(_feedback, "position:x",  10.0, 0.04)
	_shake_tween.tween_property(_feedback, "position:x", -10.0, 0.06)
	_shake_tween.tween_property(_feedback, "position:x",   7.0, 0.05)
	_shake_tween.tween_property(_feedback, "position:x",  -5.0, 0.05)
	_shake_tween.tween_property(_feedback, "position:x",   0.0, 0.05)

	_fade_feedback_after_delay(seq, 1.4)


## Hide the entire overlay with a smooth fade.
func hide_qte() -> void:
	_stop_target_pulse()
	if _fail_pulse_tween != null and _fail_pulse_tween.is_running():
		_fail_pulse_tween.kill()
	if _fade_tween != null and _fade_tween.is_running():
		_fade_tween.kill()
	_fade_tween = create_tween().set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN)
	_fade_tween.tween_property(_root_container, "modulate:a", 0.0, 0.32)


# ── Internals ────────────────────────────────────────────────────────────────

func _apply_tier_visuals(prompt_text: String, tier_index: int) -> void:
	_meter_prompt_label.text = prompt_text
	match clampi(tier_index, 1, 3):
		1:
			_meter_prompt_label.add_theme_color_override("font_color", COLOR_PROMPT_NORMAL)
			_target_zone.color = COLOR_TARGET_RED
			_pulse_period = 0.36
		2:
			_meter_prompt_label.add_theme_color_override("font_color", COLOR_PROMPT_HARD)
			_target_zone.color = Color(0.94, 0.11, 0.11, 0.96)
			_pulse_period = 0.26
		3:
			_meter_prompt_label.add_theme_color_override("font_color", COLOR_PROMPT_EXTREME)
			_target_zone.color = COLOR_TARGET_EXTREME
			_pulse_period = 0.18


func _fade_in(with_pop: bool) -> void:
	if _fade_tween != null and _fade_tween.is_running():
		_fade_tween.kill()
	_root_container.pivot_offset = _root_container.size * 0.5
	_fade_tween = create_tween().set_parallel(true).set_trans(Tween.TRANS_BACK if with_pop else Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	_fade_tween.tween_property(_root_container, "modulate:a", 1.0, 0.22)
	if with_pop:
		_root_container.scale = Vector2(0.92, 0.92)
		_fade_tween.tween_property(_root_container, "scale", Vector2.ONE, 0.24)
	else:
		_root_container.scale = Vector2.ONE


func _rebuild_hit_pips(required_hits: int) -> void:
	if _hit_pips.size() == required_hits:
		return
	for pip in _hit_pips:
		if is_instance_valid(pip):
			pip.queue_free()
	_hit_pips.clear()
	_pip_tweens.clear()
	for _i in range(required_hits):
		var pip := ColorRect.new()
		pip.custom_minimum_size = Vector2(10.0, 10.0)
		pip.pivot_offset = Vector2(5.0, 5.0)
		pip.color = COLOR_PIP_OFF
		pip.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_hit_pips_row.add_child(pip)
		_hit_pips.append(pip)
		_pip_tweens.append(null)


func _set_hits_text(hits: int, required_hits: int) -> void:
	_hits_label.text = "HITS: %d/%d" % [hits, required_hits]
	for i in range(_hit_pips.size()):
		if is_instance_valid(_hit_pips[i]):
			_hit_pips[i].color = COLOR_PIP_ON if i < hits else COLOR_PIP_OFF


func _pop_hit_pip(index: int) -> void:
	if index < 0 or index >= _hit_pips.size():
		return
	var pip := _hit_pips[index]
	if not is_instance_valid(pip):
		return
	if _pip_tweens[index] != null and _pip_tweens[index].is_running():
		_pip_tweens[index].kill()
	pip.pivot_offset = pip.size * 0.5
	pip.scale = Vector2(1.85, 1.85)
	pip.color = COLOR_PIP_FLASH
	var tw := create_tween().set_parallel(true).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw.tween_property(pip, "scale", Vector2.ONE, 0.24)
	tw.tween_property(pip, "color", COLOR_PIP_ON, 0.26)
	_pip_tweens[index] = tw


func _cascade_all_pips() -> void:
	for i in range(_hit_pips.size()):
		var pip := _hit_pips[i]
		if not is_instance_valid(pip):
			continue
		if _pip_tweens[i] != null and _pip_tweens[i].is_running():
			_pip_tweens[i].kill()
		pip.pivot_offset = pip.size * 0.5
		pip.scale = Vector2(1.9, 1.9)
		pip.color = COLOR_PIP_FLASH
		var tw := create_tween().set_parallel(true).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
		tw.tween_property(pip, "scale", Vector2.ONE, 0.28).set_delay(0.04 * float(i))
		tw.tween_property(pip, "color", COLOR_SUCCESS_FINAL, 0.30).set_delay(0.04 * float(i))
		_pip_tweens[i] = tw


func _shatter_lit_pips() -> void:
	for i in range(_hit_pips.size()):
		var pip := _hit_pips[i]
		if not is_instance_valid(pip):
			continue
		if _pip_tweens[i] != null and _pip_tweens[i].is_running():
			_pip_tweens[i].kill()
		pip.pivot_offset = pip.size * 0.5
		pip.scale = Vector2(1.4, 1.4)
		pip.color = COLOR_FAIL
		var tw := create_tween().set_parallel(true).set_trans(Tween.TRANS_EXPO).set_ease(Tween.EASE_OUT)
		tw.tween_property(pip, "scale", Vector2.ONE, 0.26)
		tw.tween_property(pip, "color", COLOR_PIP_OFF, 0.34)
		_pip_tweens[i] = tw


func _show_status_feedback(text: String, color: Color, hold: float, peak_scale: float = 1.28) -> void:
	_feedback_seq += 1
	var seq: int = _feedback_seq
	if _feedback_tween != null and _feedback_tween.is_running():
		_feedback_tween.kill()
	if _shake_tween != null and _shake_tween.is_running():
		_shake_tween.kill()

	_feedback.text = text
	_feedback.add_theme_color_override("font_color", color)
	_feedback.position.x   = 0.0
	_feedback.modulate.a   = 0.0
	_feedback.pivot_offset = _feedback.size * 0.5
	_feedback.scale        = Vector2(peak_scale, peak_scale)

	var pop := create_tween().set_parallel(true).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	pop.tween_property(_feedback, "scale",      Vector2.ONE, 0.20)
	pop.tween_property(_feedback, "modulate:a", 1.0,         0.08)

	_fade_feedback_after_delay(seq, hold)


func _fade_feedback_after_delay(seq: int, hold: float) -> void:
	await get_tree().create_timer(hold).timeout
	if seq != _feedback_seq or not is_instance_valid(_feedback):
		return
	_feedback_tween = create_tween().set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN)
	_feedback_tween.tween_property(_feedback, "modulate:a", 0.0, 0.32)


func _pulse_hits_label(flash_color: Color) -> void:
	if _hits_pulse_tween != null and _hits_pulse_tween.is_running():
		_hits_pulse_tween.kill()
	_hits_label.pivot_offset = _hits_label.size * 0.5
	_hits_label.scale        = Vector2(1.42, 1.42)
	_hits_label.add_theme_color_override("font_color", flash_color)
	_hits_pulse_tween = create_tween().set_parallel(true).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	_hits_pulse_tween.tween_property(_hits_label, "scale", Vector2.ONE, 0.26)
	_hits_pulse_tween.tween_method(_set_hits_label_color, flash_color, COLOR_HITS_NORMAL, 0.48)


func _set_hits_label_color(color: Color) -> void:
	_hits_label.add_theme_color_override("font_color", color)


func _punch_panel(peak_scale: float) -> void:
	if _panel_punch_tween != null and _panel_punch_tween.is_running():
		_panel_punch_tween.kill()
	_root_container.pivot_offset = _root_container.size * 0.5
	_root_container.scale        = Vector2(peak_scale, peak_scale)
	_outer_panel.position.y      = -3.0
	_panel_punch_tween = create_tween().set_parallel(true).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	_panel_punch_tween.tween_property(_root_container, "scale", Vector2.ONE, 0.20)
	_panel_punch_tween.tween_property(_outer_panel, "position:y", 0.0, 0.16)


func _shake_panel_violent() -> void:
	if _panel_shake_tween != null and _panel_shake_tween.is_running():
		_panel_shake_tween.kill()
	_outer_panel.pivot_offset = _outer_panel.size * 0.5
	_outer_panel.position     = Vector2.ZERO
	_outer_panel.rotation     = 0.0
	_panel_shake_tween = create_tween()
	_panel_shake_tween.tween_property(_outer_panel, "position", Vector2(11.0, -4.0), 0.03)
	_panel_shake_tween.parallel().tween_property(_outer_panel, "rotation_degrees", 1.8, 0.03)
	_panel_shake_tween.tween_property(_outer_panel, "position", Vector2(-10.0, 4.0), 0.04)
	_panel_shake_tween.parallel().tween_property(_outer_panel, "rotation_degrees", -1.6, 0.04)
	_panel_shake_tween.tween_property(_outer_panel, "position", Vector2(7.0, -2.5), 0.04)
	_panel_shake_tween.parallel().tween_property(_outer_panel, "rotation_degrees", 1.0, 0.04)
	_panel_shake_tween.tween_property(_outer_panel, "position", Vector2(-4.0, 2.0), 0.04)
	_panel_shake_tween.parallel().tween_property(_outer_panel, "rotation_degrees", -0.5, 0.04)
	_panel_shake_tween.tween_property(_outer_panel, "position", Vector2.ZERO, 0.05)
	_panel_shake_tween.parallel().tween_property(_outer_panel, "rotation_degrees", 0.0, 0.05)


func _spawn_impact_burst(center_x: float, color: Color, target_width: float, duration: float) -> void:
	if not is_instance_valid(_impact_burst):
		return
	if _burst_tween != null and _burst_tween.is_running():
		_burst_tween.kill()
	var track_w: float = _get_track_width()
	var track_h: float = _get_track_height()
	var start_w: float = 10.0
	var end_w: float   = minf(target_width, track_w)
	var start_x: float = clampf(center_x - start_w * 0.5, 0.0, maxf(0.0, track_w - start_w))
	var end_x: float   = clampf(center_x - end_w * 0.5, 0.0, maxf(0.0, track_w - end_w))

	_impact_burst.color      = color
	_impact_burst.modulate.a = 0.95
	_impact_burst.position   = Vector2(start_x, 0.0)
	_impact_burst.size       = Vector2(start_w, track_h)

	_burst_tween = create_tween().set_parallel(true).set_trans(Tween.TRANS_EXPO).set_ease(Tween.EASE_OUT)
	_burst_tween.tween_property(_impact_burst, "position:x", end_x, duration)
	_burst_tween.tween_property(_impact_burst, "size:x",     end_w, duration)
	_burst_tween.tween_property(_impact_burst, "modulate:a", 0.0,   duration)


func _spawn_target_ghost() -> void:
	if not is_instance_valid(_target_ghost) or not is_instance_valid(_target_zone):
		return
	if _target_ghost_tween != null and _target_ghost_tween.is_running():
		_target_ghost_tween.kill()
	_target_ghost.position   = _target_zone.position
	_target_ghost.size       = _target_zone.size
	_target_ghost.modulate.a = 0.72
	_target_ghost_tween = create_tween().set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	_target_ghost_tween.tween_property(_target_ghost, "modulate:a", 0.0, 0.22)


func _flash_track(color: Color, peak_alpha: float) -> void:
	if _flash_tween != null and _flash_tween.is_running():
		_flash_tween.kill()
	_track_flash.color      = color
	_track_flash.modulate.a = peak_alpha
	_flash_tween = create_tween().set_trans(Tween.TRANS_EXPO).set_ease(Tween.EASE_OUT)
	_flash_tween.tween_property(_track_flash, "modulate:a", 0.0, 0.34)


func _flash_needle_color(color: Color, duration: float) -> void:
	if _needle_tween != null and _needle_tween.is_running():
		_needle_tween.kill()
	_needle_core.color = color
	_needle_tween = create_tween().set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	_needle_tween.tween_property(_needle_core, "color", COLOR_NEEDLE_IDLE, duration)


func _screen_flash_vignette(color: Color, peak_alpha: float) -> void:
	if _screen_flash_tween != null and _screen_flash_tween.is_running():
		_screen_flash_tween.kill()
	_screen_flash.color      = color
	_screen_flash.modulate.a = peak_alpha
	_screen_flash_tween = create_tween().set_trans(Tween.TRANS_EXPO).set_ease(Tween.EASE_OUT)
	_screen_flash_tween.tween_property(_screen_flash, "modulate:a", 0.0, 0.44)


func _reset_panel_border() -> void:
	if _border_tween != null and _border_tween.is_running():
		_border_tween.kill()
	if _panel_style != null:
		_panel_style.border_color = COLOR_BORDER_IDLE
		_panel_style.shadow_color = COLOR_SHADOW_IDLE


func _panel_border_flash(border_color: Color, shadow_color: Color, duration: float) -> void:
	if _panel_style == null:
		return
	if _border_tween != null and _border_tween.is_running():
		_border_tween.kill()
	_panel_style.border_color = border_color
	_panel_style.shadow_color = shadow_color
	_border_tween = create_tween().set_parallel(true).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	_border_tween.tween_property(_panel_style, "border_color", COLOR_BORDER_IDLE, duration)
	_border_tween.tween_property(_panel_style, "shadow_color", COLOR_SHADOW_IDLE, duration)


func _play_hit_sound(pitch: float = 1.0) -> void:
	if is_instance_valid(_hit_sound):
		_hit_sound.pitch_scale = pitch
		_hit_sound.play()


func _stop_target_pulse() -> void:
	if _target_pulse_tween != null and _target_pulse_tween.is_running():
		_target_pulse_tween.kill()
	if _glow_pulse_tween != null and _glow_pulse_tween.is_running():
		_glow_pulse_tween.kill()


func _start_target_pulse() -> void:
	_stop_target_pulse()
	_target_pulse_tween = create_tween().set_loops()
	_target_pulse_tween.tween_property(_target_zone, "modulate:a", 0.72, _pulse_period).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	_target_pulse_tween.tween_property(_target_zone, "modulate:a", 1.00, _pulse_period).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)

	_glow_pulse_tween = create_tween().set_loops()
	_glow_pulse_tween.tween_property(_target_glow, "modulate:a", 0.45, _pulse_period * 1.25).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	_glow_pulse_tween.tween_property(_target_glow, "modulate:a", 1.00, _pulse_period * 1.25).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)


func _apply_target_layout(animate: bool) -> void:
	if not is_instance_valid(_track_area):
		return
	var track_w: float  = _get_track_width()
	var track_h: float  = _get_track_height()
	var target_w: float = clampf(_target_width_norm * track_w, 12.0, track_w)
	var target_x: float = clampf(
		(_target_center_norm - (_target_width_norm * 0.5)) * track_w,
		0.0, maxf(0.0, track_w - target_w)
	)

	_target_zone.size.y = track_h

	var glow_pad: float     = 8.0
	_target_glow.size.y     = track_h + glow_pad * 2.0
	_target_glow.position.y = -glow_pad

	if _target_move_tween != null and _target_move_tween.is_running():
		_target_move_tween.kill()

	if animate:
		_target_zone.modulate.a = 0.45
		_target_glow.modulate.a = 0.35
		_target_move_tween = create_tween().set_parallel(true).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
		_target_move_tween.tween_property(_target_zone, "position:x", target_x,                0.15)
		_target_move_tween.tween_property(_target_zone, "size:x",     target_w,                0.15)
		_target_move_tween.tween_property(_target_zone, "modulate:a", 1.0,                     0.18)
		_target_move_tween.tween_property(_target_glow, "position:x", target_x - glow_pad,     0.15)
		_target_move_tween.tween_property(_target_glow, "size:x",     target_w + glow_pad * 2.0, 0.15)
		_target_move_tween.tween_property(_target_glow, "modulate:a", 1.0,                     0.18)
		_start_target_pulse()
	else:
		_target_zone.position.x = target_x
		_target_zone.size.x     = target_w
		_target_zone.modulate.a = 1.0
		_target_glow.position.x = target_x - glow_pad
		_target_glow.size.x     = target_w + glow_pad * 2.0
		_target_glow.modulate.a = 1.0


func _sync_meter_geometry() -> void:
	if not _meter_panel.visible:
		return
	_apply_target_layout(false)
	set_meter_indicator(_indicator_norm)


func _get_track_width() -> float:
	if not is_instance_valid(_track_area):
		return _TRACK_FALLBACK_WIDTH
	return _track_area.size.x if _track_area.size.x > 1.0 else _TRACK_FALLBACK_WIDTH


func _get_track_height() -> float:
	if not is_instance_valid(_track_area):
		return _TRACK_FALLBACK_HEIGHT
	return _track_area.size.y if _track_area.size.y > 1.0 else _TRACK_FALLBACK_HEIGHT


## Kill all running meter-related tweens so a reset starts clean.
func _kill_all_meter_tweens() -> void:
	for tw: Tween in [
		_shake_tween, _panel_shake_tween, _panel_punch_tween,
		_feedback_tween, _target_move_tween, _target_ghost_tween,
		_flash_tween, _burst_tween, _hits_pulse_tween,
		_needle_tween, _screen_flash_tween, _border_tween,
		_fail_slam_tween, _fail_pulse_tween,
	]:
		if tw != null and tw.is_running():
			tw.kill()
	for i in range(_pip_tweens.size()):
		var ptw := _pip_tweens[i]
		if ptw != null and ptw.is_running():
			ptw.kill()
		_pip_tweens[i] = null
	# Reset any residual panel transforms from shakes/punches.
	_outer_panel.position      = Vector2.ZERO
	_outer_panel.rotation      = 0.0
	_root_container.scale      = Vector2.ONE
	_screen_flash.modulate.a   = 0.0
