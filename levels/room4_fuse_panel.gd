extends StaticBody3D

## Fuse-panel sequence controller for Room 4.
##
## State machine:
##   LOCKED   → player has no screwdriver (shows "need a tool" prompt)
##   OPEN     → screwdriver obtained, panel can be interacted
##   QTE      → three-stage repair QTE in progress
##   COMPLETE → fuse fixed, panel no longer interactive
##
## After all three QTE stages succeed:
##   • Updates task to "FIND THE WAY OUT"
##   • Gives a 3-second escape window (Matthias stays frozen)
##   • After window: restores Matthias AI (unless door QTE is running)

# ── Tunable constants ────────────────────────────────────────────────────────
const QTE_STAGE_COUNT:   int   = 3
const QTE_CLICKS_NEEDED: int   = 5     # clicks per stage to succeed
const QTE_INPUT_WINDOW:  float = 6.0   # seconds to complete a stage
const QTE_FAIL_IDLE:     float = 2.5   # seconds of no input before auto-fail
const ESCAPE_WINDOW:     float = 3.0   # seconds Matthias stays frozen after success

const PROMPT_NO_TOOL   := "LEFT CLICK TO CHECK FUSE BOX"
const PROMPT_OPEN      := "LEFT CLICK TO OPEN FUSE BOX"

const INSTRUCTIONS: Array[String] = [
	"CLICK RAPIDLY  —  Loosen the first screw",
	"CLICK RAPIDLY  —  Pry the panel open",
	"CLICK RAPIDLY  —  Reconnect the fuse",
]

# ── State ────────────────────────────────────────────────────────────────────
enum FuseState { LOCKED, OPEN, QTE, COMPLETE }

var _state:         FuseState = FuseState.LOCKED
var _qte_stage:     int   = 0
var _click_count:   int   = 0
var _stage_elapsed: float = 0.0
var _idle_elapsed:  float = 0.0

var _escape_active:  bool  = false
var _escape_elapsed: float = 0.0
var _door_qte_active: bool = false   # set by room4_door_blocker; delays AI restore

# ── Node references ──────────────────────────────────────────────────────────
var _qte_ui:    Node = null
var _brain:     Node = null   # enemy_chase_brain
var _player:    Node = null


func _ready() -> void:
	set_process(false)   # enabled only during QTE / escape window


func _find_dependencies() -> void:
	_player = get_tree().get_first_node_in_group(&"player")
	# Locate the chase brain — it lives as a child of the enemy CharacterBody3D.
	for enemy: Node in get_tree().get_nodes_in_group(&"enemy"):
		var brain := enemy.get_node_or_null("ChaseBrain") as Node
		if brain == null:
			brain = enemy.get_node_or_null("EnemyChaseBrain") as Node
		if brain == null:
			# Fallback: search all children for the script name.
			for child: Node in enemy.get_children():
				if child.get_script() != null and child.get_script().resource_path.contains("enemy_chase_brain"):
					brain = child
					break
		if brain != null:
			_brain = brain
			break
	# Locate the QTE UI CanvasLayer in the scene.
	_qte_ui = get_tree().current_scene.find_child("Room4QteUI", true, false)


# ── Interaction API (called by raycast.gd) ───────────────────────────────────

func should_show_interaction_prompt() -> bool:
	return _state in [FuseState.LOCKED, FuseState.OPEN]


func get_interaction_prompt_text() -> String:
	match _state:
		FuseState.LOCKED:
			return PROMPT_NO_TOOL
		FuseState.OPEN:
			return PROMPT_OPEN
	return ""


func interact(_interactor: Node = null) -> void:
	match _state:
		FuseState.LOCKED:
			if _player == null:
				_find_dependencies()
			if _player != null and bool(_player.get("has_screwdriver")):
				_state = FuseState.OPEN
				interact(_interactor)
			else:
				# First check — trigger the room4_sequence blackout + "Find a tool" task.
				_trigger_sequence_check()
				Captions.show_caption("The fuse is stuck. I need a tool to open it.", 2.2)
		FuseState.OPEN:
			Captions.show_task("FIX THE FUSE")
			_start_qte()


func _trigger_sequence_check() -> void:
	# Walk ancestors to call on_fuse_checked on room4_sequence (original behaviour).
	var ancestor: Node = self
	while ancestor != null:
		if ancestor.has_method(&"on_fuse_checked"):
			ancestor.call(&"on_fuse_checked")
			return
		ancestor = ancestor.get_parent()


## Called by room4_sequence.gd when the player first checks the fuse (pre-tool).
func on_fuse_checked() -> void:
	pass   # State begins at LOCKED; nothing extra needed here.

## Called by room4_door_blocker.gd when its QTE starts / ends so the escape
## window timer knows not to restore the AI mid-QTE.
func set_door_qte_active(active: bool) -> void:
	_door_qte_active = active
	if not active and not _escape_active and _state == FuseState.COMPLETE:
		# Door QTE just finished — safe to restore AI now.
		_restore_enemy_ai()


# ── QTE flow ─────────────────────────────────────────────────────────────────

func _start_qte() -> void:
	_find_dependencies()
	_state = FuseState.QTE
	_qte_stage = 0
	if _player != null and _player.has_method(&"set_qte_active"):
		_player.call(&"set_qte_active", true)
	if _brain != null and _brain.has_method(&"begin_scripted_watching_encounter"):
		_brain.call(&"begin_scripted_watching_encounter")
	set_process(true)
	_begin_stage()


func _begin_stage() -> void:
	_click_count   = 0
	_stage_elapsed = 0.0
	_idle_elapsed  = 0.0
	if _qte_ui != null and _qte_ui.has_method(&"show_fuse_stage"):
		_qte_ui.call(&"show_fuse_stage", _qte_stage + 1, QTE_STAGE_COUNT,
			INSTRUCTIONS[_qte_stage] if _qte_stage < INSTRUCTIONS.size() else "CLICK RAPIDLY")


func _process(delta: float) -> void:
	if _state == FuseState.QTE:
		_tick_qte(delta)
	if _escape_active:
		_tick_escape(delta)


func _tick_qte(delta: float) -> void:
	_stage_elapsed += delta
	_idle_elapsed  += delta

	if _stage_elapsed >= QTE_INPUT_WINDOW or _idle_elapsed >= QTE_FAIL_IDLE:
		_on_stage_fail()
		return
	# Input is handled via _unhandled_input to avoid polling every frame.


func _unhandled_input(event: InputEvent) -> void:
	if _state != FuseState.QTE:
		return
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_LEFT and mb.pressed and not mb.is_echo():
			_register_click()
			get_viewport().set_input_as_handled()


func _register_click() -> void:
	_idle_elapsed = 0.0   # reset idle timer on each click
	_click_count += 1
	if _click_count >= QTE_CLICKS_NEEDED:
		_on_stage_success()


func _on_stage_success() -> void:
	_qte_stage += 1
	if _qte_stage >= QTE_STAGE_COUNT:
		_on_qte_complete()
	else:
		_begin_stage()


func _on_stage_fail() -> void:
	_begin_stage()   # Reset the current stage — do NOT restart the whole QTE.
	if _qte_ui != null and _qte_ui.has_method(&"show_try_again"):
		_qte_ui.call(&"show_try_again")


func _on_qte_complete() -> void:
	_state = FuseState.COMPLETE

	if _qte_ui != null and _qte_ui.has_method(&"hide_qte"):
		_qte_ui.call(&"hide_qte")

	if _player != null and _player.has_method(&"set_qte_active"):
		_player.call(&"set_qte_active", false)

	Captions.show_task("FIND THE WAY OUT")
	_start_escape_window()


# ── Escape window ─────────────────────────────────────────────────────────────

func _start_escape_window() -> void:
	_escape_active  = true
	_escape_elapsed = 0.0
	# Enemy stays frozen via _scripted_watching_active until the timer ends.


func _tick_escape(delta: float) -> void:
	_escape_elapsed += delta
	if _escape_elapsed >= ESCAPE_WINDOW:
		_escape_active = false
		if not _door_qte_active:
			_restore_enemy_ai()
		# set_process to false only when both QTE and escape are done.
		if _state == FuseState.COMPLETE:
			set_process(false)


func _restore_enemy_ai() -> void:
	if _brain != null and _brain.has_method(&"end_scripted_watching_encounter"):
		_brain.call(&"end_scripted_watching_encounter")
