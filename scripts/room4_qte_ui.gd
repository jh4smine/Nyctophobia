extends CanvasLayer

## Room 4 QTE overlay — fuse repair (3-stage) and hallway door block (mash).
## This script drives a minimal, cinematic UI that deliberately keeps
## the gameplay view visible and uncluttered.

# ── References populated in _ready ──────────────────────────────────────────
@onready var _root_container: Control        = $RootContainer
@onready var _stage_label:    Label          = $RootContainer/VBox/StageLabel
@onready var _instruction:    Label          = $RootContainer/VBox/InstructionLabel
@onready var _progress_row:   HBoxContainer = $RootContainer/VBox/ProgressRow
@onready var _feedback:       Label          = $RootContainer/VBox/FeedbackLabel

const _SEGMENT_COUNT: int = 20
var _segments: Array[ColorRect] = []
var _shake_tween: Tween
var _fade_tween:  Tween

const COLOR_DIM   := Color(0.14, 0.14, 0.14, 0.9)
const COLOR_FILL  := Color(0.78, 0.78, 0.76, 1.0)
const COLOR_FAIL  := Color(0.76, 0.22, 0.22, 1.0)


func _ready() -> void:
	# Build the progress bar segments procedurally so the .tscn stays simple.
	for _i in range(_SEGMENT_COUNT):
		var seg := ColorRect.new()
		seg.custom_minimum_size = Vector2(16.0, 6.0)
		seg.color = COLOR_DIM
		_progress_row.add_child(seg)
		_segments.append(seg)

	_root_container.modulate.a = 0.0
	_root_container.visible = true
	_feedback.modulate.a    = 0.0
	layer = 10


# ── Public API ───────────────────────────────────────────────────────────────

## Show one stage of the fuse QTE.  stage is 1-based.
func show_fuse_stage(stage: int, total: int, instruction: String) -> void:
	_progress_row.visible = false
	_stage_label.text     = "STAGE  %d / %d" % [stage, total]
	_instruction.text     = instruction
	_feedback.modulate.a  = 0.0
	_fade_in()


## Show the door mashing QTE.
func show_door_qte(instruction: String) -> void:
	_progress_row.visible = true
	_stage_label.text     = ""
	_instruction.text     = instruction
	_feedback.modulate.a  = 0.0
	set_door_progress(0.0)
	_fade_in()


## Update the door mash progress bar (ratio 0.0 – 1.0).
func set_door_progress(ratio: float) -> void:
	var filled: int = roundi(clampf(ratio, 0.0, 1.0) * _SEGMENT_COUNT)
	for i in range(_SEGMENT_COUNT):
		_segments[i].color = COLOR_FILL if i < filled else COLOR_DIM


## Flash TRY AGAIN! with a horizontal shake, identical to BatteryMeter.
func show_try_again() -> void:
	_feedback.text       = "TRY AGAIN!"
	_feedback.modulate.a = 1.0

	if _shake_tween != null and _shake_tween.is_running():
		_shake_tween.kill()
	_shake_tween = create_tween()
	_shake_tween.tween_property(_feedback, "position:x",  10.0, 0.04)
	_shake_tween.tween_property(_feedback, "position:x", -10.0, 0.06)
	_shake_tween.tween_property(_feedback, "position:x",   7.0, 0.05)
	_shake_tween.tween_property(_feedback, "position:x",  -6.0, 0.05)
	_shake_tween.tween_property(_feedback, "position:x",   0.0, 0.05)

	# Fade out the label after 1.6 seconds.
	await get_tree().create_timer(1.6).timeout
	if is_instance_valid(_feedback):
		var ft := create_tween().set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN)
		ft.tween_property(_feedback, "modulate:a", 0.0, 0.4)


## Hide the entire overlay with a smooth fade.
func hide_qte() -> void:
	if _fade_tween != null and _fade_tween.is_running():
		_fade_tween.kill()
	_fade_tween = create_tween().set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN)
	_fade_tween.tween_property(_root_container, "modulate:a", 0.0, 0.35)


# ── Internals ────────────────────────────────────────────────────────────────

func _fade_in() -> void:
	if _fade_tween != null and _fade_tween.is_running():
		_fade_tween.kill()
	_fade_tween = create_tween().set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	_fade_tween.tween_property(_root_container, "modulate:a", 1.0, 0.25)
