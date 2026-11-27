extends StaticBody3D

## Fuse-panel sequence controller for Room 4.
##
## State machine:
##   LOCKED   → player has no screwdriver yet (or hasn't interacted since pickup)
##   OPEN     → screwdriver obtained, panel ready to begin repair
##   QTE      → moving-target timing meter in progress (3 hits required)
##   COMPLETE → fuse fixed, panel no longer interactive
##
## Per-hit difficulty progression on every attempt (unlimited retries):
##   Hit 1/3 (NORMAL)  — brisk speed, medium-tight zone
##   Hit 2/3 (HARD)    — smaller zone, faster needle, quicker shifts
##   Hit 3/3 (EXTREME) — narrow zone, high speed, frequent shifts (challenging & fair)
##
## After 3 successful target hits:
##   • Completes fuse repair exactly once
##   • Plays success sound, celebrates briefly, updates task to "FIND THE WAY OUT"
##   • Prevents further interaction with the completed fuse

# ── Per-hit difficulty presets ────────────────────────────────────────────────
# Keyed by hit stage: 1 = going for 1/3 (NORMAL), 2 = going for 2/3 (HARD), 3 = going for 3/3 (EXTREME)
const _HIT_TIERS := {
	1: { "target_width": 0.140, "speed": 0.92, "shift_interval": 3.20, "jitter": 0.10 },
	2: { "target_width": 0.100, "speed": 1.20, "shift_interval": 2.00, "jitter": 0.15 },
	3: { "target_width": 0.075, "speed": 1.48, "shift_interval": 1.25, "jitter": 0.20 },
}

const _TIER_PROMPTS := {
	1: "LEFT CLICK ON RED · NORMAL",
	2: "LEFT CLICK ON RED · HARD",
	3: "LEFT CLICK ON RED · EXTREME",
}

const FEEDBACK_LOCK_DURATION: float = 0.55
const COMPLETE_HIDE_DELAY: float = 0.60

# ── Tunable parameters ───────────────────────────────────────────────────────
@export_group("Fuse QTE Tuning")
@export_range(1, 5, 1) var qte_required_hits: int = 3
@export_range(0.0, 0.15, 0.01) var qte_target_edge_margin: float = 0.05
@export_range(0.1, 0.5, 0.01) var qte_min_target_shift: float = 0.24
@export_range(0.0, 0.05, 0.002) var qte_hit_edge_tolerance: float = 0.012

@export_group("Fuse QTE Audio")
## Assign the success AudioStream here (or leave null to wire later).
@export var success_sound: AudioStream
## Assign the failure AudioStream here (or leave null to wire later).
@export var fail_sound: AudioStream

const PROMPT_NO_TOOL := "LEFT CLICK TO CHECK FUSE BOX"
const PROMPT_OPEN := "LEFT CLICK TO OPEN FUSE BOX"

# ── QTE State ─────────────────────────────────────────────────────────────────
enum QteState { IDLE, RUNNING, FAILED, COMPLETED }
# Panel-level states (preserved for external callers).
enum FuseState { LOCKED, OPEN, QTE, COMPLETE }

var _fuse_state: FuseState = FuseState.LOCKED
var _qte_state: QteState   = QteState.IDLE

var _attempt: int               = 0
var _hits: int                  = 0
var _indicator_pos: float       = 0.0
var _indicator_dir: float       = 1.0
var _target_center: float       = 0.5
var _completion_triggered: bool = false
var _failure_feedback_busy: bool = false

var _current_speed: float    = 0.92
var _current_width: float    = 0.14
var _shift_interval: float   = 3.20
var _shift_jitter: float     = 0.10
var _shift_timer: float      = 0.0

var _qte_start_frame: int    = -1
var _last_input_frame: int   = -1

# ── Node references ──────────────────────────────────────────────────────────
var _qte_ui: Node = null
var _brain: Node  = null   # enemy_chase_brain
var _player: Node = null


func _ready() -> void:
	set_process(false)


# ── Dependency resolution ────────────────────────────────────────────────────

func _find_dependencies() -> void:
	var tree := get_tree()
	if tree == null:
		return
	var search_root: Node = tree.current_scene if tree.current_scene != null else tree.root

	if _player == null or not is_instance_valid(_player):
		_player = tree.get_first_node_in_group(&"player")
	if _brain == null or not is_instance_valid(_brain):
		var direct_brain := search_root.find_child("ChaseBrain", true, false)
		if direct_brain != null and direct_brain.has_method(&"begin_scripted_watching_encounter"):
			_brain = direct_brain
		else:
			for enemy: Node in tree.get_nodes_in_group(&"enemy"):
				var brain := enemy.get_node_or_null("ChaseBrain") as Node
				if brain == null:
					brain = enemy.get_node_or_null("EnemyChaseBrain") as Node
				if brain == null:
					for child: Node in enemy.get_children():
						if child.get_script() != null and child.get_script().resource_path.contains("enemy_chase_brain"):
							brain = child
							break
				if brain != null:
					_brain = brain
					break
	if _qte_ui == null or not is_instance_valid(_qte_ui):
		_qte_ui = search_root.find_child("Room4QteUI", true, false)

	# Push exported audio streams to the UI's AudioStreamPlayers.
	_sync_audio_streams()


func _sync_audio_streams() -> void:
	if _qte_ui == null:
		return
	if success_sound != null:
		var sp := _qte_ui.get_node_or_null("SuccessSound") as AudioStreamPlayer
		if sp != null and sp.stream != success_sound:
			sp.stream = success_sound
	if fail_sound != null:
		var fp := _qte_ui.get_node_or_null("FailSound") as AudioStreamPlayer
		if fp != null and fp.stream != fail_sound:
			fp.stream = fail_sound


func _player_has_screwdriver() -> bool:
	if _player == null or not is_instance_valid(_player):
		var tree := get_tree()
		if tree != null:
			_player = tree.get_first_node_in_group(&"player")
	return _player != null and bool(_player.get("has_screwdriver"))


# ── Interaction API (called by raycast.gd) ───────────────────────────────────

func should_show_interaction_prompt() -> bool:
	if _failure_feedback_busy:
		return false
	if _qte_state in [QteState.RUNNING, QteState.COMPLETED]:
		return false
	if _fuse_state == FuseState.COMPLETE:
		return false
	if _qte_state == QteState.FAILED:
		return true
	return _fuse_state in [FuseState.LOCKED, FuseState.OPEN]


func get_interaction_prompt_text() -> String:
	if _failure_feedback_busy:
		return ""
	if _qte_state == QteState.FAILED:
		return PROMPT_OPEN
	match _fuse_state:
		FuseState.LOCKED:
			return PROMPT_OPEN if _player_has_screwdriver() else PROMPT_NO_TOOL
		FuseState.OPEN:
			return PROMPT_OPEN
	return ""


func interact(_interactor: Node = null) -> void:
	if _failure_feedback_busy:
		return
	if _qte_state == QteState.RUNNING or _qte_state == QteState.COMPLETED:
		return

	# Retry after failure — player clicked the fuse again.
	if _qte_state == QteState.FAILED:
		_retry_qte()
		return

	match _fuse_state:
		FuseState.LOCKED:
			_find_dependencies()
			if _player_has_screwdriver():
				_fuse_state = FuseState.OPEN
				interact(_interactor)
			else:
				if not _trigger_sequence_check():
					Captions.show_caption("The fuse is stuck. I need a tool to open it.", 2.2)
		FuseState.OPEN:
			Captions.show_task("Task: Fix the fuse")
			_start_qte()


func _trigger_sequence_check() -> bool:
	var sequence := get_tree().get_first_node_in_group(&"room4_sequence")
	if is_instance_valid(sequence) and sequence.has_method(&"on_fuse_checked"):
		var already_checked: bool = bool(sequence.get("_fuse_checked"))
		sequence.call(&"on_fuse_checked")
		return not already_checked
	var ancestor: Node = get_parent()
	while ancestor != null:
		if ancestor.has_method(&"on_fuse_checked"):
			ancestor.call(&"on_fuse_checked")
			return true
		ancestor = ancestor.get_parent()
	return false


## Called by room4_sequence.gd on first pre-tool check.
func on_fuse_checked() -> void:
	pass


# ── Moving Target Meter QTE ──────────────────────────────────────────────────

func _current_hit_tier() -> int:
	return clampi(_hits + 1, 1, 3)


func _apply_stage_difficulty() -> void:
	var tier_key: int = _current_hit_tier()
	var d: Dictionary = _HIT_TIERS[tier_key]
	_current_width  = d["target_width"]
	_current_speed  = d["speed"]
	_shift_interval = d["shift_interval"]
	_shift_jitter   = d["jitter"]
	_schedule_next_shift()


func _schedule_next_shift() -> void:
	var lo: float = maxf(0.45, _shift_interval * (1.0 - _shift_jitter))
	var hi: float = _shift_interval * (1.0 + _shift_jitter)
	_shift_timer = randf_range(lo, hi)


func _start_qte() -> void:
	if _qte_state in [QteState.RUNNING, QteState.COMPLETED]:
		return
	_find_dependencies()

	_attempt += 1
	_fuse_state            = FuseState.QTE
	_qte_state             = QteState.RUNNING
	_hits                  = 0
	_completion_triggered  = false
	_failure_feedback_busy = false
	_indicator_pos         = 0.0
	_indicator_dir         = 1.0

	_apply_stage_difficulty()
	_target_center = _pick_new_target_center(false)

	var frame_now: int = Engine.get_process_frames()
	_qte_start_frame   = frame_now
	_last_input_frame  = frame_now

	if _player != null and _player.has_method(&"set_qte_active"):
		_player.call(&"set_qte_active", true)

	# Reset meter UI before showing — clears leftover state from previous attempts.
	if _qte_ui != null and _qte_ui.has_method(&"reset_meter"):
		_qte_ui.call(&"reset_meter")
	if _qte_ui != null and _qte_ui.has_method(&"show_fuse_meter"):
		var tier: int = _current_hit_tier()
		_qte_ui.call(
			&"show_fuse_meter",
			_hits,
			qte_required_hits,
			_target_center,
			_current_width,
			_indicator_pos,
			_TIER_PROMPTS[tier],
			tier
		)
	set_process(true)


func _retry_qte() -> void:
	_qte_state = QteState.IDLE
	_start_qte()


func _process(delta: float) -> void:
	if _qte_state == QteState.RUNNING:
		_tick_meter(delta)


func _tick_meter(delta: float) -> void:
	# Bounce indicator smoothly across the track.
	_indicator_pos += _indicator_dir * _current_speed * delta
	while _indicator_pos > 1.0 or _indicator_pos < 0.0:
		if _indicator_pos > 1.0:
			_indicator_pos = 2.0 - _indicator_pos
			_indicator_dir = -1.0
		elif _indicator_pos < 0.0:
			_indicator_pos = -_indicator_pos
			_indicator_dir = 1.0
	_indicator_pos = clampf(_indicator_pos, 0.0, 1.0)

	if _qte_ui != null and _qte_ui.has_method(&"set_meter_indicator"):
		_qte_ui.call(&"set_meter_indicator", _indicator_pos)

	# Periodic target repositioning — defer briefly if the needle is near the target
	# so shifts feel tense and reactive rather than teleporting mid-click.
	_shift_timer -= delta
	if _shift_timer <= 0.0:
		if absf(_indicator_pos - _target_center) <= (_current_width * 0.5 + 0.08):
			_shift_timer = 0.16
			return
		_schedule_next_shift()
		_target_center = _pick_new_target_center(true)
		if _qte_ui != null and _qte_ui.has_method(&"update_target_zone"):
			_qte_ui.call(&"update_target_zone", _target_center, _current_width, true)


func _unhandled_input(event: InputEvent) -> void:
	if _qte_state != QteState.RUNNING or _completion_triggered:
		return

	var is_qte_press: bool = false
	if event.is_action_pressed(&"interact", false):
		is_qte_press = true
	elif event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_LEFT and mb.pressed and not mb.is_echo():
			is_qte_press = true

	if not is_qte_press:
		return

	var viewport := get_viewport()
	if viewport != null:
		viewport.set_input_as_handled()

	var frame_now: int = Engine.get_process_frames()
	if frame_now == _qte_start_frame or frame_now == _last_input_frame:
		return
	_last_input_frame = frame_now

	_evaluate_meter_input()


func _evaluate_meter_input() -> void:
	if _is_indicator_inside_target():
		_on_hit_success()
	else:
		_on_hit_miss()


func _is_indicator_inside_target() -> bool:
	var half_zone: float = (_current_width * 0.5) + qte_hit_edge_tolerance
	return absf(_indicator_pos - _target_center) <= half_zone


func _on_hit_success() -> void:
	if _completion_triggered or _qte_state != QteState.RUNNING:
		return
	_hits += 1

	if _hits >= qte_required_hits:
		if _qte_ui != null and _qte_ui.has_method(&"on_meter_hit"):
			_qte_ui.call(&"on_meter_hit", _hits, qte_required_hits, _target_center, _current_width, "", 3)
		_on_qte_complete()
		return

	# Escalate immediately to the next hit tier (1/3 NORMAL -> 2/3 HARD -> 3/3 EXTREME).
	_apply_stage_difficulty()
	_target_center = _pick_new_target_center(true)
	var next_tier: int = _current_hit_tier()
	if _qte_ui != null and _qte_ui.has_method(&"on_meter_hit"):
		_qte_ui.call(
			&"on_meter_hit",
			_hits,
			qte_required_hits,
			_target_center,
			_current_width,
			_TIER_PROMPTS[next_tier],
			next_tier
		)


func _on_hit_miss() -> void:
	if _completion_triggered or _qte_state != QteState.RUNNING:
		return

	# Stop the meter immediately and lock interaction during failure feedback.
	_qte_state             = QteState.FAILED
	_failure_feedback_busy = true
	set_process(false)

	# Visual feedback — recoil shake, flash, screen vignette.
	if _qte_ui != null and _qte_ui.has_method(&"on_meter_miss"):
		_qte_ui.call(&"on_meter_miss")

	# Play failure sound exactly once.
	if _qte_ui != null and _qte_ui.has_method(&"play_fail_sound"):
		_qte_ui.call(&"play_fail_sound")

	# Release player from QTE lock so they can walk back to the fuse after feedback.
	if _player != null and _player.has_method(&"set_qte_active"):
		_player.call(&"set_qte_active", false)

	_show_failure_after_feedback()


func _show_failure_after_feedback() -> void:
	await get_tree().create_timer(FEEDBACK_LOCK_DURATION).timeout

	_failure_feedback_busy = false
	if _qte_state != QteState.FAILED:
		return

	# Show persistent failure prompt until the player clicks the fuse again (unlimited retries).
	if _qte_ui != null and _qte_ui.has_method(&"show_failure_message"):
		_qte_ui.call(&"show_failure_message", "FAILED", "CLICK THE FUSE TO TRY AGAIN")


func _pick_new_target_center(avoid_previous: bool) -> float:
	var half_w: float = clampf(_current_width * 0.5, 0.02, 0.25)
	var min_center: float = clampf(half_w + qte_target_edge_margin, half_w, 0.45)
	var max_center: float = clampf(1.0 - half_w - qte_target_edge_margin, 0.55, 1.0 - half_w)

	if not avoid_previous:
		return randf_range(min_center, max_center)

	var left_min: float = min_center
	var left_max: float = minf(max_center, _target_center - qte_min_target_shift)
	var left_len: float = maxf(0.0, left_max - left_min)

	var right_min: float = maxf(min_center, _target_center + qte_min_target_shift)
	var right_max: float = max_center
	var right_len: float = maxf(0.0, right_max - right_min)

	var total_len: float = left_len + right_len
	if total_len > 0.001:
		var pick: float = randf_range(0.0, total_len)
		if pick <= left_len:
			return left_min + pick
		return right_min + (pick - left_len)

	# Fallback if shift >= available span: jump to farthest valid edge.
	return min_center if absf(_target_center - min_center) >= absf(_target_center - max_center) else max_center


func _on_qte_complete() -> void:
	if _completion_triggered:
		return
	_completion_triggered = true
	_qte_state  = QteState.COMPLETED
	_fuse_state = FuseState.COMPLETE
	set_process(false)

	# Play success sound exactly once.
	if _qte_ui != null and _qte_ui.has_method(&"play_success_sound"):
		_qte_ui.call(&"play_success_sound")

	if _player != null and _player.has_method(&"set_qte_active"):
		_player.call(&"set_qte_active", false)

	Captions.show_task("FIND THE WAY OUT")

	# Hold briefly so the player sees the "FUSE FIXED!" burst and all lit pips before fading out.
	await get_tree().create_timer(COMPLETE_HIDE_DELAY).timeout
	if is_inside_tree() and _qte_ui != null and _qte_ui.has_method(&"hide_qte"):
		_qte_ui.call(&"hide_qte")
