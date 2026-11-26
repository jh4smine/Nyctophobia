extends CanvasLayer

@onready var label: Label = $Label
@onready var task_label: Label = $Label2
@onready var clue_label: Label = $ClueLabel
@onready var sfx: AudioStreamPlayer = $TypeSound

const CHAR_TIME := 0.04
var _id := 0
var _caption_content_height := 28.0
var _task_tween: Tween

func show_caption(text: String, hold: float = 2.0, char_time: float = CHAR_TIME) -> void:
	_id += 1
	var my_id := _id
	var use_sound := not text.begins_with("[")
	sfx.stop()
	label.text = text
	_update_caption_height()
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


func show_caption_bottom_center(text: String, hold: float = 2.0) -> void:
	var previous_alignment := label.horizontal_alignment
	var previous_anchors := Vector4(
		label.anchor_left,
		label.anchor_top,
		label.anchor_right,
		label.anchor_bottom
	)
	var previous_offsets := Vector4(
		label.offset_left,
		label.offset_top,
		label.offset_right,
		label.offset_bottom
	)
	label.anchor_left = 0.0
	label.anchor_right = 1.0
	label.anchor_top = 1.0
	label.anchor_bottom = 1.0
	label.offset_left = 32.0
	label.offset_right = -32.0
	label.offset_top = -112.0
	label.offset_bottom = -84.0
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	await show_caption(text, hold)
	label.horizontal_alignment = previous_alignment
	label.anchor_left = previous_anchors.x
	label.anchor_top = previous_anchors.y
	label.anchor_right = previous_anchors.z
	label.anchor_bottom = previous_anchors.w
	label.offset_left = previous_offsets.x
	label.offset_top = previous_offsets.y
	label.offset_right = previous_offsets.z
	label.offset_bottom = previous_offsets.w

func get_caption_height() -> float:
	return _caption_content_height

func _update_caption_height() -> void:
	var line_height := label.get_line_height()
	_caption_content_height = maxf(28.0, float(label.get_line_count()) * line_height)
	label.offset_top = label.offset_bottom - _caption_content_height

func show_task(text: String, clue_text: String = "") -> void:
	if _task_tween:
		_task_tween.kill()
	task_label.text = text
	task_label.modulate.a = 0.0
	task_label.visible = true
	clue_label.text = clue_text
	clue_label.modulate.a = 0.0
	clue_label.visible = not clue_text.is_empty()
	_task_tween = create_tween().set_parallel(true)
	_task_tween.tween_property(task_label, "modulate:a", 1.0, 0.5)
	if clue_label.visible:
		_task_tween.tween_property(clue_label, "modulate:a", 1.0, 0.5)

func clear_task() -> void:
	if _task_tween:
		_task_tween.kill()
	if not task_label.visible:
		task_label.text = ""
		clue_label.text = ""
		clue_label.visible = false
		return
	_task_tween = create_tween()
	_task_tween.tween_property(task_label, "modulate:a", 0.0, 0.4)
	if clue_label.visible:
		_task_tween.parallel().tween_property(clue_label, "modulate:a", 0.0, 0.4)
	await _task_tween.finished
	task_label.text = ""
	task_label.visible = false
	clue_label.text = ""
	clue_label.visible = false

func clear_caption() -> void:
	_id += 1
	sfx.stop()
	label.text = ""
	label.visible_characters = 0
	label.visible = false
