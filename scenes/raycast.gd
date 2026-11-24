extends RayCast3D

const DOOR_PROMPT_TEXT: String = "LEFT CLICK TO INTERACT"
const FLASHLIGHT_PICKUP_PROMPT_TEXT: String = "LEFT CLICK TO PICK UP FLASHLIGHT"
const BLOCKED_PROMPT_SUPPRESSION_MSEC: int = 3600

@onready var interaction_prompt: Control = get_node_or_null("../../../../InteractionPrompt/PromptRow") as Control
@onready var interaction_prompt_text: Label = get_node_or_null("../../../../InteractionPrompt/PromptRow/Label") as Label
@onready var player: Node = get_node_or_null("../../../..")

var _prompt_requested: bool = false
var _prompt_text: String = ""
var _prompt_suppressed_until_msec: int = 0
var _prompt_tween: Tween


func _ready() -> void:
	if interaction_prompt != null:
		interaction_prompt.modulate.a = 0.0
		interaction_prompt.hide()
	_apply_prompt_layout(false)


func _process(_delta: float) -> void:
	_update_interaction_prompt()

	if not Input.is_action_just_pressed(&"interact"):
		return
	var flashlight_pickup: Node = _get_available_flashlight_pickup()
	if flashlight_pickup != null:
		if flashlight_pickup.has_method(&"interact"):
			flashlight_pickup.call(&"interact")
		return
	if not is_colliding():
		return

	var hit_object: Object = get_collider()
	if hit_object == null:
		return
	if hit_object.has_method(&"can_player_interact"):
		if not bool(hit_object.call(&"can_player_interact", player)):
			_suppress_interaction_prompt(BLOCKED_PROMPT_SUPPRESSION_MSEC)
			return
	if hit_object.has_method(&"interact"):
		hit_object.call(&"interact")


func _update_interaction_prompt() -> void:
	var requested_text: String = ""
	var is_flashlight_pickup_prompt: bool = false
	if _get_available_flashlight_pickup() != null:
		requested_text = FLASHLIGHT_PICKUP_PROMPT_TEXT
		is_flashlight_pickup_prompt = true
	elif _is_drawer_targeted():
		requested_text = DOOR_PROMPT_TEXT
	elif Time.get_ticks_msec() >= _prompt_suppressed_until_msec and is_colliding():
		var hit_object: Object = get_collider()
		if hit_object != null and hit_object.has_method(&"should_show_interaction_prompt"):
			if bool(hit_object.call(&"should_show_interaction_prompt")):
				requested_text = DOOR_PROMPT_TEXT

	var should_show: bool = not requested_text.is_empty()
	if should_show == _prompt_requested and requested_text == _prompt_text:
		return

	_prompt_requested = should_show
	_prompt_text = requested_text
	if interaction_prompt == null:
		return
	if _prompt_tween != null and _prompt_tween.is_running():
		_prompt_tween.kill()

	if should_show:
		_apply_prompt_layout(is_flashlight_pickup_prompt)
		if interaction_prompt_text != null:
			interaction_prompt_text.text = requested_text
		interaction_prompt.show()
		_prompt_tween = create_tween().set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
		_prompt_tween.tween_property(interaction_prompt, "modulate:a", 1.0, 0.18)
	else:
		_prompt_tween = create_tween().set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN)
		_prompt_tween.tween_property(interaction_prompt, "modulate:a", 0.0, 0.14)
		_prompt_tween.tween_callback(_hide_prompt_after_fade)


func _get_available_flashlight_pickup() -> Node:
	for candidate: Node in get_tree().get_nodes_in_group(&"flashlight_pickups"):
		if not is_instance_valid(candidate) or not candidate.has_method(&"is_interaction_available"):
			continue
		if bool(candidate.call(&"is_interaction_available")):
			return candidate
	return null


func _is_drawer_targeted() -> bool:
	for drawer: Node in get_tree().get_nodes_in_group(&"interactable_drawers"):
		if is_instance_valid(drawer) and drawer.has_method(&"is_targeted") and bool(drawer.call(&"is_targeted")):
			return true
	return false


func _suppress_interaction_prompt(duration_msec: int) -> void:
	_prompt_suppressed_until_msec = Time.get_ticks_msec() + duration_msec
	_update_interaction_prompt()


func _apply_prompt_layout(for_flashlight_pickup: bool) -> void:
	if interaction_prompt == null:
		return
	if for_flashlight_pickup:
		interaction_prompt.anchor_left = 0.0
		interaction_prompt.anchor_top = 0.0
		interaction_prompt.anchor_right = 0.0
		interaction_prompt.anchor_bottom = 0.0
		interaction_prompt.offset_left = 32.0
		interaction_prompt.offset_top = 140.0
		interaction_prompt.offset_right = 420.0
		interaction_prompt.offset_bottom = 178.0
		if interaction_prompt is HBoxContainer:
			(interaction_prompt as HBoxContainer).alignment = BoxContainer.ALIGNMENT_BEGIN
		return

	interaction_prompt.anchor_left = 0.5
	interaction_prompt.anchor_top = 1.0
	interaction_prompt.anchor_right = 0.5
	interaction_prompt.anchor_bottom = 1.0
	interaction_prompt.offset_left = -180.0
	interaction_prompt.offset_top = -92.0
	interaction_prompt.offset_right = 180.0
	interaction_prompt.offset_bottom = -54.0
	if interaction_prompt is HBoxContainer:
		(interaction_prompt as HBoxContainer).alignment = BoxContainer.ALIGNMENT_CENTER


func _hide_prompt_after_fade() -> void:
	if not _prompt_requested and interaction_prompt != null:
		interaction_prompt.hide()
		_apply_prompt_layout(false)
