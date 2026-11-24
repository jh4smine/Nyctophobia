extends Control

const REFERENCE_HEIGHT := 1080.0
const TITLE_SIZE := 72.0
const MENU_SIZE := 21.0
const ROW_HEIGHT := 48.0
const ROW_GAP := 18.0
const INDICATOR_GAP := 24.0
const INDICATOR_HEIGHT := 44.0
const BUTTON_WIDTH := 320.0

const INACTIVE_COLOR := Color("#92969B")
const ACTIVE_COLOR := Color("#D5D2CA")

@onready var _title: Label = $GameTitle
@onready var _menu_stack: VBoxContainer = $MenuStack
@onready var _rows: Array[HBoxContainer] = [
	$"MenuStack/New Game Row",
	$"MenuStack/Load Game Row",
	$"MenuStack/Settings Row",
	$"MenuStack/Quit Game Row",
]
@onready var _buttons: Array[Button] = [
	$"MenuStack/New Game Row/New Game",
	$"MenuStack/Load Game Row/Load Game",
	$"MenuStack/Settings Row/Settings",
	$"MenuStack/Quit Game Row/Quit game",
]
@onready var _indicators: Array[ColorRect] = [
	$"MenuStack/New Game Row/NewGameIndicator",
	$"MenuStack/Load Game Row/LoadGameIndicator",
	$"MenuStack/Settings Row/SettingsIndicator",
	$"MenuStack/Quit Game Row/QuitGameIndicator",
]

var _focused_button: Button
var _hovered_button: Button
var _selected_button: Button
var _selection_tween: Tween
var _using_mouse := false


func _ready() -> void:
	_apply_reference_scale()
	get_viewport().size_changed.connect(_apply_reference_scale)

	for index in range(_buttons.size()):
		var button := _buttons[index]
		button.add_theme_color_override("font_color", Color.WHITE)
		button.add_theme_color_override("font_hover_color", Color.WHITE)
		button.add_theme_color_override("font_focus_color", Color.WHITE)
		button.add_theme_color_override("font_pressed_color", Color.WHITE)
		button.add_theme_color_override("font_hover_pressed_color", Color.WHITE)
		button.add_theme_color_override("font_disabled_color", Color.WHITE)
		button.modulate = INACTIVE_COLOR
		button.mouse_entered.connect(_on_button_mouse_entered.bind(button))
		button.mouse_exited.connect(_on_button_mouse_exited.bind(button))
		button.focus_entered.connect(_on_button_focus_entered.bind(button))
		button.focus_exited.connect(_on_button_focus_exited.bind(button))

		_indicators[index].modulate.a = 0.0

	_focused_button = _buttons[0]
	_focused_button.grab_focus()
	_refresh_selection(true)


func _input(event: InputEvent) -> void:
	if event is InputEventMouseMotion or event is InputEventMouseButton:
		_using_mouse = true
	elif event is InputEventKey or event is InputEventJoypadButton or event is InputEventJoypadMotion:
		if _using_mouse:
			_using_mouse = false
			_refresh_selection()


func _apply_reference_scale() -> void:
	var viewport_height := get_viewport_rect().size.y
	if viewport_height <= 0.0:
		return

	var ui_scale := viewport_height / REFERENCE_HEIGHT
	_title.add_theme_font_size_override("font_size", maxi(1, roundi(TITLE_SIZE * ui_scale)))
	_menu_stack.add_theme_constant_override("separation", maxi(0, roundi(ROW_GAP * ui_scale)))

	for row in _rows:
		row.custom_minimum_size.y = ROW_HEIGHT * ui_scale
		row.add_theme_constant_override("separation", maxi(0, roundi(INDICATOR_GAP * ui_scale)))

	for index in range(_buttons.size()):
		_buttons[index].custom_minimum_size = Vector2(BUTTON_WIDTH * ui_scale, ROW_HEIGHT * ui_scale)
		_buttons[index].add_theme_font_size_override("font_size", maxi(1, roundi(MENU_SIZE * ui_scale)))
		_indicators[index].custom_minimum_size = Vector2(
			maxi(1, roundi(2.0 * ui_scale)),
			INDICATOR_HEIGHT * ui_scale
		)


func _on_button_mouse_entered(button: Button) -> void:
	_hovered_button = button
	_refresh_selection()


func _on_button_mouse_exited(button: Button) -> void:
	if _hovered_button == button:
		_hovered_button = null
	_refresh_selection()


func _on_button_focus_entered(button: Button) -> void:
	_focused_button = button
	_refresh_selection()


func _on_button_focus_exited(button: Button) -> void:
	if _focused_button == button:
		_focused_button = null
	call_deferred("_refresh_selection", false)


func _refresh_selection(immediate: bool = false) -> void:
	if _buttons.is_empty():
		return

	var next_button: Button = _buttons[0]
	if not _using_mouse and is_instance_valid(_focused_button):
		next_button = _focused_button
	elif _using_mouse and is_instance_valid(_hovered_button):
		next_button = _hovered_button
	elif is_instance_valid(_focused_button):
		next_button = _focused_button

	if next_button == _selected_button:
		return

	if _selection_tween != null and _selection_tween.is_running():
		_selection_tween.kill()

	_selected_button = next_button
	if not immediate:
		_selection_tween = create_tween().set_parallel(true)
		_selection_tween.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)

	for index in range(_buttons.size()):
		var is_selected := _buttons[index] == _selected_button
		var target_color := ACTIVE_COLOR if is_selected else INACTIVE_COLOR
		var target_alpha := 1.0 if is_selected else 0.0
		if immediate:
			_buttons[index].modulate = target_color
			_indicators[index].modulate.a = target_alpha
		else:
			_selection_tween.tween_property(_buttons[index], "modulate", target_color, 0.15)
			_selection_tween.tween_property(_indicators[index], "modulate:a", target_alpha, 0.15)


func _on_new_game_pressed() -> void:
	get_tree().change_scene_to_file("res://levels/main_house.tscn")


func _on_load_game_pressed() -> void:
	get_tree().change_scene_to_file("res://levels/main_house.tscn")


func _on_settings_pressed() -> void:
	get_tree().change_scene_to_file("res://scenes/setting.tscn")


func _on_quit_game_pressed() -> void:
	get_tree().quit()
