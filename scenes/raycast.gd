extends RayCast3D

const DOOR_PROMPT_TEXT: String = "LEFT CLICK TO INTERACT"
const FLASHLIGHT_PICKUP_PROMPT_TEXT: String = "LEFT CLICK TO PICK UP FLASHLIGHT"
const BLOCKED_PROMPT_SUPPRESSION_MSEC: int = 3600
@export_range(1.0, 3.0, 0.1) var interaction_range: float = 2.2

@onready var prompt_stack: VBoxContainer = get_node_or_null("../../../../InteractionPrompt/PromptStack") as VBoxContainer
@onready var interaction_prompt: Control = get_node_or_null("../../../../InteractionPrompt/PromptStack/PromptRow") as Control
@onready var interaction_prompt_text: Label = get_node_or_null("../../../../InteractionPrompt/PromptStack/PromptRow/Label") as Label
@onready var flashlight_instruction: Control = get_node_or_null("../../../../InteractionPrompt/PromptStack/FlashlightInstruction") as Control
@onready var player: Node = get_node_or_null("../../../..")
@onready var dialogue_caption: Label = get_node_or_null("/root/Captions/Label") as Label
@onready var captions_layer: Node = get_node_or_null("/root/Captions")

var _prompt_requested: bool = false
var _prompt_text: String = ""
var _prompt_suppressed_until_msec: int = 0
var _prompt_tween: Tween
var _stack_tween: Tween
var _layout_signature: Vector2 = Vector2(-1.0, -1.0)


func _ready() -> void:
	target_position = Vector3(0.0, 0.0, -interaction_range)
	if interaction_prompt != null:
		interaction_prompt.modulate.a = 0.0
		interaction_prompt.hide()


func _process(_delta: float) -> void:
	force_raycast_update()
	_update_interaction_prompt()
	_update_prompt_layout()

	if not Input.is_action_just_pressed(&"interact"):
		return
	var flashlight_pickup: Node = _get_available_flashlight_pickup()
	if flashlight_pickup != null:
		if flashlight_pickup.has_method(&"interact"):
			flashlight_pickup.call(&"interact")
		return
	var nearby_switch := _get_nearby_wall_switch()
	if nearby_switch != null and nearby_switch.has_method(&"can_interact_from_camera"):
		var camera := get_viewport().get_camera_3d()
		if bool(nearby_switch.call(&"can_interact_from_camera", camera, player)):
			nearby_switch.call(&"interact")
			return
	# Drawer scripts own both their 1.25 m prompt and click validation.
	# Do not let the longer shared door ray bypass that per-drawer limit.
	if _is_drawer_targeted():
		return
	if not is_colliding():
		return

	var hit_object: Object = _resolve_interaction_target(get_collider())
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
	if _get_available_flashlight_pickup() != null:
		requested_text = FLASHLIGHT_PICKUP_PROMPT_TEXT
	elif _is_drawer_targeted():
		requested_text = DOOR_PROMPT_TEXT
	elif Time.get_ticks_msec() >= _prompt_suppressed_until_msec and _is_wall_switch_in_range():
		requested_text = "LEFT CLICK TO TURN ON LIGHT"
	elif Time.get_ticks_msec() >= _prompt_suppressed_until_msec and is_colliding():
		var hit_object: Object = _resolve_interaction_target(get_collider())
		if hit_object != null and hit_object.has_method(&"should_show_interaction_prompt"):
			if bool(hit_object.call(&"should_show_interaction_prompt")):
				requested_text = str(hit_object.call(&"get_interaction_prompt_text")) if hit_object.has_method(&"get_interaction_prompt_text") else DOOR_PROMPT_TEXT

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


func _resolve_interaction_target(hit_object: Object) -> Object:
	if hit_object is Node and hit_object.is_in_group(&"wall4_switch_target"):
		return hit_object.get_meta(&"switch_controller", null)
	return hit_object


func _is_wall_switch_in_range() -> bool:
	return _get_nearby_wall_switch() != null


func _get_nearby_wall_switch() -> Node:
	for switch: Node in get_tree().get_nodes_in_group(&"wall_switch_interactions"):
		if is_instance_valid(switch) and switch.has_method(&"should_show_interaction_prompt"):
			if bool(switch.call(&"should_show_interaction_prompt")):
				return switch
	return null


func _update_prompt_layout() -> void:
	if prompt_stack == null or interaction_prompt == null or flashlight_instruction == null:
		return
	var both_visible := interaction_prompt.visible and flashlight_instruction.visible
	var caption_height := 0.0
	if is_instance_valid(dialogue_caption) and dialogue_caption.visible:
		caption_height = float(captions_layer.call("get_caption_height")) if captions_layer != null and captions_layer.has_method("get_caption_height") else dialogue_caption.size.y
	var signature := Vector2(1.0 if both_visible else 0.0, caption_height)
	if signature.is_equal_approx(_layout_signature):
		return
	_layout_signature = signature
	if _stack_tween != null and _stack_tween.is_running():
		_stack_tween.kill()
	_stack_tween = create_tween().set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	var base_top := -144.0 if both_visible else -92.0
	var base_bottom := -54.0
	var caption_lift := caption_height + 54.0 if caption_height > 0.0 else 0.0
	_stack_tween.set_parallel(true)
	_stack_tween.tween_property(prompt_stack, "offset_top", base_top - caption_lift, 0.24)
	_stack_tween.tween_property(prompt_stack, "offset_bottom", base_bottom - caption_lift, 0.24)


func _is_drawer_targeted() -> bool:
	for drawer: Node in get_tree().get_nodes_in_group(&"interactable_drawers"):
		if is_instance_valid(drawer) and drawer.has_method(&"is_targeted") and bool(drawer.call(&"is_targeted")):
			return true
	return false


func _suppress_interaction_prompt(duration_msec: int) -> void:
	_prompt_suppressed_until_msec = Time.get_ticks_msec() + duration_msec
	_update_interaction_prompt()


func _hide_prompt_after_fade() -> void:
	if not _prompt_requested and interaction_prompt != null:
		interaction_prompt.hide()
