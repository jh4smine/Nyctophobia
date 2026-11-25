extends Control

const REFERENCE_HEIGHT := 1080.0
const TITLE_SIZE := 72.0
const MENU_SIZE := 28.0
const ROW_HEIGHT := 56.0
const ROW_GAP := 14.0
const INDICATOR_GAP := 24.0
const INDICATOR_HEIGHT := 44.0
const BUTTON_WIDTH := 320.0
const EXIT_GAP := 72.0
const MENU_FONT: Font = preload("res://assets/UI/font/Inter-Variable.ttf")
const DISPLAY_FONT: Font = preload("res://assets/UI/font/CormorantGaramond-Variable.ttf")

const INACTIVE_COLOR := Color("#92969B")
const ACTIVE_COLOR := Color("#D5D2CA")

@onready var _title: Label = $GameTitle
@onready var _hover_sound: AudioStreamPlayer = $HoverSound
@onready var _menu_stack: VBoxContainer = $MenuStack
@onready var _rows: Array[HBoxContainer] = [
	$"MenuStack/New Game Row",
	$"MenuStack/Load Game Row",
	$"MenuStack/Quit Game Row",
]
@onready var _buttons: Array[Button] = [
	$"MenuStack/New Game Row/New Game",
	$"MenuStack/Load Game Row/Load Game",
	$"MenuStack/Quit Game Row/Quit game",
]
@onready var _indicators: Array[ColorRect] = [
	$"MenuStack/New Game Row/NewGameIndicator",
	$"MenuStack/Load Game Row/LoadGameIndicator",
	$"MenuStack/Quit Game Row/QuitGameIndicator",
]

var _focused_button: Button
var _hovered_button: Button
var _selected_button: Button
var _selection_tween: Tween
var _using_mouse := false
var _exit_overlay: Control
var _exit_panel: PanelContainer
var _exit_title: Label
var _exit_message: Label
var _exit_yes_button: Button
var _exit_no_button: Button
var _starting_new_game := false


func _ready() -> void:
	_build_exit_confirmation()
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
		button.focus_mode = Control.FOCUS_NONE

		_indicators[index].modulate.a = 0.0

	for button in _buttons:
		button.modulate = INACTIVE_COLOR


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
	$"MenuStack/ExitSpacing".custom_minimum_size.y = EXIT_GAP * ui_scale
	if is_instance_valid(_exit_panel):
		_exit_panel.custom_minimum_size = Vector2(460.0, 278.0) * ui_scale
		_exit_panel.offset_left = -230.0 * ui_scale
		_exit_panel.offset_top = -139.0 * ui_scale
		_exit_panel.offset_right = 230.0 * ui_scale
		_exit_panel.offset_bottom = 139.0 * ui_scale
		_exit_title.add_theme_font_size_override("font_size", maxi(1, roundi(34.0 * ui_scale)))
		_exit_message.add_theme_font_size_override("font_size", maxi(1, roundi(18.0 * ui_scale)))
		for button in [_exit_yes_button, _exit_no_button]:
			button.custom_minimum_size = Vector2(150.0, 48.0) * ui_scale
			button.add_theme_font_size_override("font_size", maxi(1, roundi(18.0 * ui_scale)))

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
	if _selected_button != button:
		_hover_sound.play()
	_refresh_selection()


func _on_button_mouse_exited(button: Button) -> void:
	if _hovered_button == button:
		_hovered_button = null
	_refresh_selection()


func _refresh_selection(immediate: bool = false) -> void:
	if _buttons.is_empty():
		return
	var next_button: Button = _hovered_button if is_instance_valid(_hovered_button) else null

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
	if _starting_new_game:
		return
	_starting_new_game = true
	for button in _buttons:
		button.disabled = true
	await SceneTransition.change_scene_with_fade("res://cutscenes/first_cut_scene.tscn", true)


func _on_load_game_pressed() -> void:
	get_tree().change_scene_to_file("res://levels/main_house.tscn")


func _on_quit_game_pressed() -> void:
	_exit_overlay.show()


func _build_exit_confirmation() -> void:
	_exit_overlay = Control.new()
	_exit_overlay.name = "ExitConfirmation"
	_exit_overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_exit_overlay.z_index = 50
	_exit_overlay.visible = false
	add_child(_exit_overlay)

	var dimmer := ColorRect.new()
	dimmer.color = Color(0.015, 0.020, 0.027, 0.82)
	dimmer.mouse_filter = Control.MOUSE_FILTER_STOP
	dimmer.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_exit_overlay.add_child(dimmer)

	_exit_panel = PanelContainer.new()
	_exit_panel.name = "ExitPanel"
	_exit_panel.set_anchors_preset(Control.PRESET_CENTER)
	_exit_panel.custom_minimum_size = Vector2(460.0, 278.0)
	_exit_panel.add_theme_stylebox_override("panel", _make_exit_panel_style())
	_exit_overlay.add_child(_exit_panel)

	var content := VBoxContainer.new()
	content.alignment = BoxContainer.ALIGNMENT_CENTER
	content.add_theme_constant_override("separation", 14)
	_exit_panel.add_child(content)

	_exit_title = Label.new()
	_exit_title.text = "ARE YOU SURE?"
	_exit_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_exit_title.add_theme_font_override("font", DISPLAY_FONT)
	_exit_title.add_theme_color_override("font_color", Color("#D5A44A"))
	_exit_title.add_theme_font_size_override("font_size", 34)
	content.add_child(_exit_title)

	var rule := ColorRect.new()
	rule.color = Color("#684A3B")
	rule.custom_minimum_size = Vector2(54.0, 1.0)
	rule.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	content.add_child(rule)

	_exit_message = Label.new()
	_exit_message.text = ""
	_exit_message.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_exit_message.add_theme_font_override("font", MENU_FONT)
	_exit_message.add_theme_color_override("font_color", Color("#B7B8B8"))
	_exit_message.add_theme_font_size_override("font_size", 18)
	content.add_child(_exit_message)

	var actions := HBoxContainer.new()
	actions.alignment = BoxContainer.ALIGNMENT_CENTER
	actions.add_theme_constant_override("separation", 18)
	content.add_child(actions)

	_exit_yes_button = _make_exit_button("YES, EXIT", true)
	_exit_yes_button.pressed.connect(get_tree().quit)
	actions.add_child(_exit_yes_button)
	_exit_no_button = _make_exit_button("NO, STAY", false)
	_exit_no_button.pressed.connect(_exit_overlay.hide)
	actions.add_child(_exit_no_button)


func _make_exit_panel_style() -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = Color("#10151B")
	style.border_color = Color("#684A3B")
	style.set_border_width_all(1)
	style.set_corner_radius_all(3)
	style.content_margin_left = 34.0
	style.content_margin_right = 34.0
	style.content_margin_top = 28.0
	style.content_margin_bottom = 28.0
	return style


func _make_exit_button(button_text: String, is_primary: bool) -> Button:
	var button := Button.new()
	button.text = button_text
	button.focus_mode = Control.FOCUS_NONE
	button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	button.add_theme_font_override("font", MENU_FONT)
	button.add_theme_color_override("font_color", Color("#D5D2CA"))
	button.add_theme_color_override("font_hover_color", Color("#F0D39A"))
	button.add_theme_font_size_override("font_size", 18)
	var normal := StyleBoxFlat.new()
	normal.bg_color = Color("#201B19") if is_primary else Color("#10151B")
	normal.border_color = Color("#8B6246") if is_primary else Color("#46505A")
	normal.set_border_width_all(1)
	normal.set_corner_radius_all(2)
	var hover := normal.duplicate() as StyleBoxFlat
	hover.bg_color = Color("#32251D") if is_primary else Color("#1B242C")
	hover.border_color = Color("#D5A44A")
	button.add_theme_stylebox_override("normal", normal)
	button.add_theme_stylebox_override("hover", hover)
	button.add_theme_stylebox_override("pressed", hover)
	button.add_theme_stylebox_override("focus", normal)
	return button
