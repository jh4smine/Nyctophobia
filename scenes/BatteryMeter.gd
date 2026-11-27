extends CanvasLayer

@onready var segment_row: HBoxContainer = $HudRoot/HudStack/BatteryPanel/BatteryRow/SegmentRow
@onready var battery_state_label: Label = $HudRoot/BatteryStateLabel
@onready var battery_status: Label = $HudRoot/HudStack/BatteryStatus
@onready var battery_notice: Label = $HudRoot/HudStack/BatteryNotice
@onready var no_spare_alert: Control = $HudRoot/HudStack/NoSpareAlert
@onready var no_spare_alert_text: Label = $HudRoot/HudStack/NoSpareAlert/Text

const COLOR_SEGMENT_NORMAL := Color("#45c46a")
const COLOR_SEGMENT_LOW := Color("#f0a23b")
const COLOR_SEGMENT_CRITICAL := Color("#e65353")
const COLOR_SEGMENT_EMPTY := Color("#35434c")
const COLOR_STATUS_NORMAL := Color("#a3b2bb")
const COLOR_STATUS_CRITICAL := Color("#e65353")

var current_battery: float = 100.0
var max_battery: float = 100.0
var spare_count: int = 0
var max_spare_count: int = 6
var player: Node
var _segments: Array[ColorRect] = []
var _segment_tweens: Array[Tween] = []
var _segment_target_colors: Array[Color] = []
var _notice_sequence: int = 0
var _no_spare_tween: Tween
var _no_spare_shake_tween: Tween


func _ready() -> void:
	for index: int in range(5):
		var segment := segment_row.get_node("Segment%d" % (index + 1)) as ColorRect
		_segments.append(segment)
		_segment_tweens.append(null)
		_segment_target_colors.append(segment.color)
	update_battery_display()


func _process(_delta: float) -> void:
	if player == null:
		player = get_tree().get_first_node_in_group("player")
		visible = false
		return
	var flashlight_value: Variant = player.get("has_flashlight")
	visible = flashlight_value is bool and flashlight_value
	if not visible:
		return
	var current_value: Variant = player.get("current_battery")
	var maximum_value: Variant = player.get("max_battery")
	if current_value is int or current_value is float:
		current_battery = float(current_value)
	if maximum_value is int or maximum_value is float:
		max_battery = float(maximum_value)
	update_battery_display()


func update_battery_display() -> void:
	var safe_maximum: float = maxf(max_battery, 0.001)
	var battery_ratio: float = clampf(current_battery / safe_maximum, 0.0, 1.0)
	var active_segments: int = mini(5, ceili(battery_ratio * 5.0))
	var active_color: Color = COLOR_SEGMENT_NORMAL
	if active_segments >= 4:
		battery_state_label.text = "FULL"
		battery_state_label.add_theme_color_override("font_color", COLOR_SEGMENT_NORMAL)
	elif active_segments >= 2:
		battery_state_label.text = "DRAINING"
		battery_state_label.add_theme_color_override("font_color", COLOR_SEGMENT_LOW)
	else:
		battery_state_label.text = "CRIT"
		battery_state_label.add_theme_color_override("font_color", COLOR_SEGMENT_CRITICAL)
	if active_segments == 1:
		active_color = COLOR_SEGMENT_CRITICAL
	elif active_segments <= 3 and active_segments > 0:
		active_color = COLOR_SEGMENT_LOW

	for index: int in range(_segments.size()):
		var target_color: Color = active_color if index < active_segments else COLOR_SEGMENT_EMPTY
		if target_color.is_equal_approx(_segment_target_colors[index]):
			continue
		_segment_target_colors[index] = target_color
		if _segment_tweens[index] != null and _segment_tweens[index].is_running():
			_segment_tweens[index].kill()
		_segment_tweens[index] = create_tween().set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
		_segment_tweens[index].tween_property(_segments[index], "color", target_color, 0.28)
	_update_battery_status(battery_ratio)


func set_spares(count: int, max_count: int) -> void:
	spare_count = count
	max_spare_count = max_count
	battery_status.text = "SPARE %d/%d" % [spare_count, max_spare_count]
	_update_battery_status(clampf(current_battery / maxf(max_battery, 0.001), 0.0, 1.0))


func _update_battery_status(battery_ratio: float) -> void:
	battery_status.text = "SPARE %d/%d" % [spare_count, max_spare_count]
	battery_status.show()
	if battery_ratio <= 0.2:
		battery_notice.text = "BATTERY IS LOW · PRESS R TO RELOAD"
		battery_notice.add_theme_color_override("font_color", COLOR_STATUS_CRITICAL)
		battery_notice.show()
	else:
		battery_notice.hide()


func show_no_spare_alert() -> void:
	_notice_sequence += 1
	var sequence := _notice_sequence
	if _no_spare_tween != null and _no_spare_tween.is_running():
		_no_spare_tween.kill()
	if _no_spare_shake_tween != null and _no_spare_shake_tween.is_running():
		_no_spare_shake_tween.kill()
	no_spare_alert_text.position = Vector2.ZERO
	no_spare_alert_text.modulate.a = 0.0
	no_spare_alert.show()
	_no_spare_tween = create_tween()
	_no_spare_tween.tween_property(no_spare_alert_text, "modulate:a", 1.0, 0.1)
	_no_spare_shake_tween = create_tween()
	_no_spare_shake_tween.tween_property(no_spare_alert_text, "position:x", 7.0, 0.04)
	_no_spare_shake_tween.tween_property(no_spare_alert_text, "position:x", -7.0, 0.06)
	_no_spare_shake_tween.tween_property(no_spare_alert_text, "position:x", 5.0, 0.05)
	_no_spare_shake_tween.tween_property(no_spare_alert_text, "position:x", -4.0, 0.05)
	_no_spare_shake_tween.tween_property(no_spare_alert_text, "position", Vector2.ZERO, 0.05)
	_clear_no_spare_alert_after_delay(sequence)


func _clear_no_spare_alert_after_delay(sequence: int) -> void:
	await get_tree().create_timer(1.4).timeout
	if sequence != _notice_sequence or not is_instance_valid(no_spare_alert):
		return
	_no_spare_tween = create_tween().set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN)
	_no_spare_tween.tween_property(no_spare_alert_text, "modulate:a", 0.0, 0.4)
	await get_tree().create_timer(0.4).timeout
	if sequence == _notice_sequence and is_instance_valid(no_spare_alert):
		no_spare_alert.hide()
