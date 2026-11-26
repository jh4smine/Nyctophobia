extends StaticBody3D

## Fuse-panel sequence controller for Room 4.
##
## State machine:
##   LOCKED   → player has no screwdriver yet (or hasn't interacted since pickup)
##   OPEN     → screwdriver obtained, panel ready to begin repair
##   QTE      → moving-target timing meter in progress (3 hits required)
##   COMPLETE → fuse fixed, panel no longer interactive
##
## After 3 successful target hits:
##   • Completes fuse repair exactly once
##   • Updates task to "FIND THE WAY OUT"
##   • Gives a 3-second escape window (Matthias stays watched-locked)
##   • After window: restores Matthias AI (unless hallway door QTE is running)

# ── Tunable timing meter parameters ──────────────────────────────────────────
@export_group("Fuse QTE Tuning")
@export_range(1, 5, 1) var qte_required_hits: int = 3
@export_range(0.2, 2.5, 0.05) var qte_indicator_speed: float = 0.95
@export_range(0.06, 0.4, 0.01) var qte_target_width: float = 0.16
@export_range(0.0, 0.15, 0.01) var qte_target_edge_margin: float = 0.05
@export_range(0.1, 0.5, 0.01) var qte_min_target_shift: float = 0.24
@export_range(0.0, 0.05, 0.002) var qte_hit_edge_tolerance: float = 0.008
@export_range(0.5, 10.0, 0.5) var escape_window_seconds: float = 3.0

const PROMPT_NO_TOOL := "LEFT CLICK TO CHECK FUSE BOX"
const PROMPT_OPEN := "LEFT CLICK TO OPEN FUSE BOX"
const QTE_PROMPT_TEXT := "LEFT CLICK ON RED"

# ── State ────────────────────────────────────────────────────────────────────
enum FuseState { LOCKED, OPEN, QTE, COMPLETE }

var _state: FuseState = FuseState.LOCKED
var _hits: int = 0
var _indicator_pos: float = 0.0
var _indicator_dir: float = 1.0
var _target_center: float = 0.5
var _completion_triggered: bool = false

var _qte_start_frame: int = -1
var _last_input_frame: int = -1

var _escape_active: bool = false
var _escape_elapsed: float = 0.0
var _door_qte_active: bool = false   # set by room4_door_blocker; delays AI restore

# ── Node references ──────────────────────────────────────────────────────────
var _qte_ui: Node = null
var _brain: Node = null   # enemy_chase_brain
var _player: Node = null


func _ready() -> void:
	set_process(false)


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


func _player_has_screwdriver() -> bool:
	if _player == null or not is_instance_valid(_player):
		var tree := get_tree()
		if tree != null:
			_player = tree.get_first_node_in_group(&"player")
	return _player != null and bool(_player.get("has_screwdriver"))


# ── Interaction API (called by raycast.gd) ───────────────────────────────────

func should_show_interaction_prompt() -> bool:
	return _state in [FuseState.LOCKED, FuseState.OPEN]


func get_interaction_prompt_text() -> String:
	match _state:
		FuseState.LOCKED:
			return PROMPT_OPEN if _player_has_screwdriver() else PROMPT_NO_TOOL
		FuseState.OPEN:
			return PROMPT_OPEN
	return ""


func interact(_interactor: Node = null) -> void:
	match _state:
		FuseState.LOCKED:
			_find_dependencies()
			if _player_has_screwdriver():
				_state = FuseState.OPEN
				interact(_interactor)
			else:
				# Trigger Room 4 blackout + "Task: Find a tool" on first pre-tool check.
				_trigger_sequence_check()
				Captions.show_caption("The fuse is stuck. I need a tool to open it.", 2.2)
		FuseState.OPEN:
			Captions.show_task("FIX THE FUSE")
			_start_qte()


func _trigger_sequence_check() -> void:
	var ancestor: Node = self
	while ancestor != null:
		if ancestor.has_method(&"on_fuse_checked"):
			ancestor.call(&"on_fuse_checked")
			return
		ancestor = ancestor.get_parent()


## Called by room4_sequence.gd on first pre-tool check.
func on_fuse_checked() -> void:
	pass


## Called by room4_door_blocker.gd when its QTE starts / ends so the escape
## window timer does not restore Matthias AI while the door QTE is active.
func set_door_qte_active(active: bool) -> void:
	_door_qte_active = active
	if not active and not _escape_active and _state == FuseState.COMPLETE:
		_restore_enemy_ai()


# ── Moving Target Meter QTE ──────────────────────────────────────────────────

func _start_qte() -> void:
	if _state == FuseState.QTE or _state == FuseState.COMPLETE:
		return
	_find_dependencies()
	_state = FuseState.QTE
	_hits = 0
	_completion_triggered = false
	_indicator_pos = 0.0
	_indicator_dir = 1.0
	_target_center = _pick_new_target_center(false)

	var frame_now: int = Engine.get_process_frames()
	_qte_start_frame = frame_now
	_last_input_frame = frame_now

	if _player != null and _player.has_method(&"set_qte_active"):
		_player.call(&"set_qte_active", true)
	if _brain != null and _brain.has_method(&"begin_scripted_watching_encounter"):
		_brain.call(&"begin_scripted_watching_encounter")

	if _qte_ui != null and _qte_ui.has_method(&"show_fuse_meter"):
		_qte_ui.call(
			&"show_fuse_meter",
			_hits,
			qte_required_hits,
			_target_center,
			qte_target_width,
			_indicator_pos,
			QTE_PROMPT_TEXT
		)
	set_process(true)


func _process(delta: float) -> void:
	if _state == FuseState.QTE:
		_tick_meter(delta)
	if _escape_active:
		_tick_escape(delta)


func _tick_meter(delta: float) -> void:
	_indicator_pos += _indicator_dir * qte_indicator_speed * delta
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


func _unhandled_input(event: InputEvent) -> void:
	if _state != FuseState.QTE or _completion_triggered:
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
	var half_zone: float = (qte_target_width * 0.5) + qte_hit_edge_tolerance
	return absf(_indicator_pos - _target_center) <= half_zone


func _on_hit_success() -> void:
	if _completion_triggered or _state != FuseState.QTE:
		return
	_hits += 1

	if _hits >= qte_required_hits:
		if _qte_ui != null and _qte_ui.has_method(&"on_meter_hit"):
			_qte_ui.call(&"on_meter_hit", _hits, qte_required_hits, _target_center, qte_target_width)
		_on_qte_complete()
		return

	_target_center = _pick_new_target_center(true)
	if _qte_ui != null and _qte_ui.has_method(&"on_meter_hit"):
		_qte_ui.call(&"on_meter_hit", _hits, qte_required_hits, _target_center, qte_target_width)


func _on_hit_miss() -> void:
	if _completion_triggered or _state != FuseState.QTE:
		return
	_hits = 0
	if _qte_ui != null and _qte_ui.has_method(&"on_meter_miss"):
		_qte_ui.call(&"on_meter_miss", _hits, qte_required_hits)


func _pick_new_target_center(avoid_previous: bool) -> float:
	var half_w: float = clampf(qte_target_width * 0.5, 0.02, 0.25)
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
	_state = FuseState.COMPLETE

	if _qte_ui != null and _qte_ui.has_method(&"hide_qte"):
		_qte_ui.call(&"hide_qte")

	if _player != null and _player.has_method(&"set_qte_active"):
		_player.call(&"set_qte_active", false)

	Captions.show_task("FIND THE WAY OUT")
	_start_escape_window()


# ── Escape window ────────────────────────────────────────────────────────────

func _start_escape_window() -> void:
	_escape_active = true
	_escape_elapsed = 0.0
	set_process(true)


func _tick_escape(delta: float) -> void:
	_escape_elapsed += delta
	if _escape_elapsed >= escape_window_seconds:
		_escape_active = false
		if not _door_qte_active:
			_restore_enemy_ai()
		if _state == FuseState.COMPLETE:
			set_process(false)


func _restore_enemy_ai() -> void:
	if _brain != null and is_instance_valid(_brain) and _brain.has_method(&"end_scripted_watching_encounter"):
		_brain.call(&"end_scripted_watching_encounter")
