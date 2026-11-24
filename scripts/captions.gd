extends CanvasLayer

@onready var label: Label = $Label
@onready var task_label: Label = $Label2
@onready var sfx: AudioStreamPlayer = $TypeSound

const CHAR_TIME := 0.04
var _id := 0
var _task_tween: Tween

func show_caption(text: String, hold: float = 2.0, char_time: float = CHAR_TIME) -> void:
	_id += 1
	var my_id := _id
	var use_sound := not text.begins_with("[")
	sfx.stop()
	label.text = text
	label.visible_characters = 0
	label.visible = true
	for i in text.length():
		if my_id != _id:
			return
		label.visible_characters = i + 1
		if use_sound and text[i] != " " and i % 2 == 0:
			sfx.pitch_scale = randf_range(0.9, 1.1)
			sfx.play()
		await get_tree().create_timer(char_time).timeout
	sfx.stop()
	await get_tree().create_timer(hold).timeout
	if my_id == _id:
		label.visible = false

func show_task(text: String) -> void:
	if _task_tween:
		_task_tween.kill()
	task_label.text = text
	task_label.modulate.a = 0.0
	task_label.visible = true
	_task_tween = create_tween()
	_task_tween.tween_property(task_label, "modulate:a", 1.0, 0.5)

func clear_task() -> void:
	if _task_tween:
		_task_tween.kill()
	if not task_label.visible:
		task_label.text = ""
		return
	_task_tween = create_tween()
	_task_tween.tween_property(task_label, "modulate:a", 0.0, 0.4)
	await _task_tween.finished
	task_label.text = ""
	task_label.visible = false
	
