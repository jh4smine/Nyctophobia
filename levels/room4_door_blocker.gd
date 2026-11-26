extends StaticBody3D

## Hallway Door Blocker — a plank/bar across Door5 that the player must
## mash-click to remove before they can exit through Door5.
##
## Mechanics
## ─────────────────────────────────────────────────────────────────────────
##  • Blocks Door5 until cleared (sets door.interactable = false).
##  • On interact: starts a button-mash QTE using the shared Room4QteUI.
##  • Player must land MASH_CLICKS_NEEDED clicks within MASH_WINDOW seconds.
##  • Progress is shown on the QTE progress bar.
##  • On success: hides self, re-enables Door5, informs fuse panel the door
##    QTE is finished, and completes the final objective.

const MASH_CLICKS_NEEDED: int   = 25
const MASH_WINDOW:        float = 12.0
const PROMPT_TEXT:        String = "LEFT CLICK TO REMOVE BLOCKAGE"
const INSTRUCTION:        String = "CLICK RAPIDLY  —  Force the blockage clear"

var _active:   bool = false
var _done:     bool = false
var _clicks:   int  = 0
var _elapsed:  float = 0.0

var _qte_ui:    Node = null
var _door5:     Node = null   # Door5 (door.gd instance)
var _fuse_panel: Node = null  # room4_fuse_panel


func _ready() -> void:
	set_process(false)


func _find_dependencies() -> void:
	# QTE UI.
	_qte_ui = get_tree().current_scene.find_child("Room4QteUI", true, false)

	# Door5 by unique_id group or name.
	_door5 = get_tree().current_scene.find_child("Door5", true, false)

	# Fuse panel — first node with the script.
	for n: Node in get_tree().current_scene.find_children("*", "StaticBody3D", true, false):
		if n.get_script() != null and n.get_script().resource_path.contains("room4_fuse_panel"):
			_fuse_panel = n
			break

	# Lock Door5 so it cannot be opened while the blocker is present.
	if _door5 != null and _door5.has_method(&"should_show_interaction_prompt"):
		_door5.set(&"interactable", false)


# ── Interaction API (called by raycast.gd) ──────────────────────────────────

func should_show_interaction_prompt() -> bool:
	return not _done and not _active


func get_interaction_prompt_text() -> String:
	return PROMPT_TEXT


func interact(_interactor: Node = null) -> void:
	if _done or _active:
		return
	_find_dependencies()

	# Notify fuse panel that the door QTE is starting.
	if _fuse_panel != null and _fuse_panel.has_method(&"set_door_qte_active"):
		_fuse_panel.call(&"set_door_qte_active", true)

	_active  = true
	_clicks  = 0
	_elapsed = 0.0

	if _qte_ui != null and _qte_ui.has_method(&"show_door_qte"):
		_qte_ui.call(&"show_door_qte", INSTRUCTION)

	set_process(true)


# ── Mash loop ───────────────────────────────────────────────────────────────

func _unhandled_input(event: InputEvent) -> void:
	if not _active:
		return
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_LEFT and mb.pressed and not mb.is_echo():
			_register_click()
			get_viewport().set_input_as_handled()


func _register_click() -> void:
	_clicks += 1
	var ratio: float = clampf(float(_clicks) / float(MASH_CLICKS_NEEDED), 0.0, 1.0)
	if _qte_ui != null and _qte_ui.has_method(&"set_door_progress"):
		_qte_ui.call(&"set_door_progress", ratio)
	if _clicks >= MASH_CLICKS_NEEDED:
		_on_success()


func _process(delta: float) -> void:
	if not _active:
		return
	_elapsed += delta
	if _elapsed >= MASH_WINDOW:
		# Time ran out — restart the mash attempt.
		_clicks  = 0
		_elapsed = 0.0
		if _qte_ui != null:
			if _qte_ui.has_method(&"set_door_progress"):
				_qte_ui.call(&"set_door_progress", 0.0)
			if _qte_ui.has_method(&"show_try_again"):
				_qte_ui.call(&"show_try_again")


# ── Success ──────────────────────────────────────────────────────────────────

func _on_success() -> void:
	_active = true   # keep true briefly while we clean up
	_done   = true
	set_process(false)

	if _qte_ui != null and _qte_ui.has_method(&"hide_qte"):
		_qte_ui.call(&"hide_qte")

	# Unlock Door5.
	if _door5 != null:
		_door5.set(&"interactable", true)

	# Notify fuse panel.
	if _fuse_panel != null and _fuse_panel.has_method(&"set_door_qte_active"):
		_fuse_panel.call(&"set_door_qte_active", false)

	Captions.show_task("FIND THE WAY OUT")

	# Remove self from the scene with a brief delay so the player sees the result.
	await get_tree().create_timer(0.4).timeout
	if is_instance_valid(self):
		queue_free()
