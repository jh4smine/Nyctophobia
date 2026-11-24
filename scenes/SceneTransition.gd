extends CanvasLayer

@onready var animation_player: AnimationPlayer = $ColorRect/Fade_to_black
@onready var quote_label: Label = $Label

const FADE_ANIMATION: StringName = &"faded_to_black"

var is_transitioning: bool = false
var quote_text: String = "You can lock the door, turn off the lights, and tell yourself it never happened"


func _ready() -> void:
	if is_instance_valid(quote_label):
		quote_label.text = ""
		quote_label.modulate.a = 0.0


func change_scene(target_scene_path: String) -> void:
	if is_transitioning:
		return

	if not is_instance_valid(animation_player):
		push_error("AnimationPlayer not found! Check the node path.")
		return

	if not ResourceLoader.exists(target_scene_path):
		push_error("Scene does not exist: " + target_scene_path)
		return

	is_transitioning = true

	animation_player.play(FADE_ANIMATION)
	await animation_player.animation_finished

	# Type out the text while the screen is black, then fade it out
	if is_instance_valid(quote_label):
		await _type_text(quote_text)
		await _fade_out_text(1.0)

	# Change scene
	var error: Error = get_tree().change_scene_to_file(target_scene_path)

	if error != OK:
		push_error("Failed to change scene '%s': %s" % [target_scene_path, error_string(error)])
		animation_player.play_backwards(FADE_ANIMATION)
		await animation_player.animation_finished
		is_transitioning = false
		return

	# Wait for the new scene
	await get_tree().scene_changed

	animation_player.play_backwards(FADE_ANIMATION)
	await animation_player.animation_finished

	is_transitioning = false


func _type_text(full_text: String) -> void:
	quote_label.text = full_text
	quote_label.visible_characters = 0
	quote_label.modulate.a = 1.0

	for i in range(full_text.length()):
		quote_label.visible_characters = i + 1
		await get_tree().create_timer(0.05).timeout

	# Pause so the player can finish reading
	await get_tree().create_timer(2.0).timeout


func _fade_out_text(duration: float = 1.0) -> void:
	var tween := create_tween()
	tween.set_trans(Tween.TRANS_SINE)
	tween.set_ease(Tween.EASE_OUT)
	tween.tween_property(quote_label, "modulate:a", 0.0, duration)
	await tween.finished

	quote_label.text = ""
	quote_label.visible_characters = -1
