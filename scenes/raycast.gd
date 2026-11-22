extends RayCast3D

@onready var interaction_prompt: Control = get_node_or_null("../../../../InteractionPrompt/PromptRow") as Control
@onready var interaction_prompt_text: Label = get_node_or_null("../../../../InteractionPrompt/PromptRow/Label") as Label

var _prompt_requested: bool = false
var _prompt_tween: Tween


func _ready() -> void:
	if interaction_prompt != null:
		interaction_prompt.modulate.a = 0.0
		interaction_prompt.hide()


func _process(_delta: float) -> void:
	_update_interaction_prompt()

	if Input.is_action_just_pressed("interact"):
		if is_colliding():
			var hitObj = get_collider()
			if hitObj.has_method("interact"):
				hitObj.interact()


func _update_interaction_prompt() -> void:
	var should_show: bool = false
	if is_colliding():
		var hit_object: Object = get_collider()
		if hit_object != null and hit_object.has_method("should_show_interaction_prompt"):
			should_show = hit_object.should_show_interaction_prompt()

	if should_show == _prompt_requested:
		return

	_prompt_requested = should_show
	if interaction_prompt == null:
		return
	if _prompt_tween != null and _prompt_tween.is_running():
		_prompt_tween.kill()

	if should_show:
		if interaction_prompt_text != null:
			interaction_prompt_text.text = "LEFT CLICK TO INTERACT"
		interaction_prompt.show()
		_prompt_tween = create_tween().set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
		_prompt_tween.tween_property(interaction_prompt, "modulate:a", 1.0, 0.18)
	else:
		_prompt_tween = create_tween().set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN)
		_prompt_tween.tween_property(interaction_prompt, "modulate:a", 0.0, 0.14)
		_prompt_tween.tween_callback(_hide_prompt_after_fade)


func _hide_prompt_after_fade() -> void:
	if not _prompt_requested and interaction_prompt != null:
		interaction_prompt.hide()
