extends Node

signal skip_pressed

const CAPTION_FONT: Font = preload("res://assets/UI/font/bulletinV1.ttf")
const PROMPT_FADE_SECONDS: float = 1.4

var _animation_player: AnimationPlayer
var _next_scene_path: String
var _skip_callback: Callable = Callable()
var _skip_available: bool = false
var _transitioning: bool = false
var _prompt_label: Label
var _prompt_tween: Tween


func setup(
	animation_player: AnimationPlayer,
	next_scene_path: String,
	prompt_delay_seconds: float = 0.0
) -> void:
	_animation_player = animation_player
	_next_scene_path = next_scene_path
	_show_prompt_after_delay(prompt_delay_seconds)


func setup_for_callback(callback: Callable) -> void:
	_skip_callback = callback
	_skip_available = true
	_build_prompt()


func _show_prompt_after_delay(delay_seconds: float) -> void:
	if delay_seconds > 0.0:
		await get_tree().create_timer(delay_seconds).timeout
	if not is_inside_tree() or _transitioning:
		return
	_skip_available = true
	_build_prompt()


func _unhandled_input(event: InputEvent) -> void:
	if not _skip_available or _transitioning:
		return
	if not event is InputEventKey:
		return
	var key_event := event as InputEventKey
	if not key_event.pressed or key_event.echo or key_event.keycode != KEY_SPACE:
		return

	get_viewport().set_input_as_handled()
	_skip_to_next_scene()


func is_transitioning() -> bool:
	return _transitioning


func _build_prompt() -> void:
	var overlay := CanvasLayer.new()
	overlay.layer = 20
	add_child(overlay)

	_prompt_label = Label.new()
	_prompt_label.name = "SkipPrompt"
	_prompt_label.text = "PRESS SPACE TO SKIP"
	_prompt_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_prompt_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_prompt_label.anchor_left = 0.0
	_prompt_label.anchor_right = 1.0
	_prompt_label.anchor_top = 1.0
	_prompt_label.anchor_bottom = 1.0
	_prompt_label.offset_left = 0.0
	_prompt_label.offset_right = 0.0
	# Keep the prompt below the regular lower-third caption line.
	_prompt_label.offset_top = -54.0
	_prompt_label.offset_bottom = -28.0
	var prompt_settings := LabelSettings.new()
	prompt_settings.font = CAPTION_FONT
	prompt_settings.font_size = 16
	prompt_settings.font_color = Color(0.88, 0.88, 0.88, 1.0)
	_prompt_label.label_settings = prompt_settings
	_prompt_label.modulate.a = 0.0
	_prompt_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	overlay.add_child(_prompt_label)

	_prompt_tween = create_tween().set_loops()
	_prompt_tween.tween_property(_prompt_label, "modulate:a", 1.0, PROMPT_FADE_SECONDS)
	_prompt_tween.tween_property(_prompt_label, "modulate:a", 0.0, PROMPT_FADE_SECONDS)


func _skip_to_next_scene() -> void:
	_transitioning = true
	if is_instance_valid(_animation_player):
		_animation_player.stop()
	if _prompt_tween != null and _prompt_tween.is_running():
		_prompt_tween.kill()
	if _skip_callback.is_valid():
		_skip_callback.call_deferred()
		return

	var transition := get_node_or_null("/root/SceneTransition")
	if transition == null or not transition.has_method(&"change_scene_with_fade"):
		_on_transition_failed()
		return
	transition.call_deferred(
		&"change_scene_with_fade",
		_next_scene_path,
		false,
		false,
		false,
		Callable(self, "_on_transition_failed")
	)


func _on_transition_failed() -> void:
	_transitioning = false
	_skip_available = true
	if is_instance_valid(_animation_player):
		_animation_player.play(_animation_player.current_animation)
	if is_instance_valid(_prompt_label):
		_prompt_tween = create_tween().set_loops()
		_prompt_tween.tween_property(_prompt_label, "modulate:a", 1.0, PROMPT_FADE_SECONDS)
		_prompt_tween.tween_property(_prompt_label, "modulate:a", 0.0, PROMPT_FADE_SECONDS)
