extends Control

signal prompt_revealed(transition_token: int)

const INTRO_DELAY: float = 0.12
const INTRO_FADE_DURATION: float = 0.48
const INTRO_SLIDE_DISTANCE: float = 12.0

const PROMPTS: Dictionary = {
	&"slow_walk": {
		"narrative": "SOMEONE CAN HEAR YOU...",
		"key": "CTRL",
		"action": "TO WALK QUIETLY",
		"peek": false,
	},
	&"peek": {
		"narrative": "DON'T EXPOSE YOURSELF.",
		"key": "Q",
		"action": "TO PEEK",
		"peek": true,
	},
	&"sprint": {
		"narrative": "IT'S GETTING CLOSER...",
		"key": "SHIFT",
		"action": "TO SPRINT",
		"peek": false,
	},
	&"look_back": {
		"narrative": "IT'S RIGHT BEHIND YOU...",
		"key": "ALT",
		"action": "TO LOOK BACK",
		"peek": false,
	},
}

@onready var _narrative_label: Label = $TutorialLayout/TutorialStack/Narrative
@onready var _layout: MarginContainer = $TutorialLayout
@onready var _hold_label: Label = $TutorialLayout/TutorialStack/InstructionRow/Hold
@onready var _keycap: PanelContainer = $TutorialLayout/TutorialStack/InstructionRow/KeyGroup/Keycap
@onready var _key_label: Label = $TutorialLayout/TutorialStack/InstructionRow/KeyGroup/Keycap/Key
@onready var _peek_separator: Label = $TutorialLayout/TutorialStack/InstructionRow/KeyGroup/PeekSeparator
@onready var _peek_right_keycap: PanelContainer = $TutorialLayout/TutorialStack/InstructionRow/KeyGroup/PeekRightKeycap
@onready var _peek_right_key_label: Label = $TutorialLayout/TutorialStack/InstructionRow/KeyGroup/PeekRightKeycap/PeekRightKey
@onready var _action_label: Label = $TutorialLayout/TutorialStack/InstructionRow/Action
@onready var _countdown_bar: ProgressBar = $TutorialLayout/TutorialStack/CountdownSpacing/CountdownCenter/Countdown

var _layout_top_offset: float = 0.0
var _layout_bottom_offset: float = 0.0
var _transition_serial: int = 0
var _intro_tween: Tween
var _exit_tween: Tween


func _ready() -> void:
	_layout_top_offset = _layout.offset_top
	_layout_bottom_offset = _layout.offset_bottom
	_layout.visible = false
	_countdown_bar.visible = false


func present(
	tutorial_id: StringName,
	transition_token: int
) -> void:
	var prompt: Dictionary = PROMPTS.get(tutorial_id, {})
	if prompt.is_empty():
		push_error("Unknown movement tutorial presentation: %s" % tutorial_id)
		return

	_kill_tween(_intro_tween)
	_kill_tween(_exit_tween)
	_transition_serial += 1
	var serial: int = _transition_serial
	_layout.visible = true
	_apply_prompt(prompt)
	_layout.modulate.a = 0.0
	_layout.offset_top = _layout_top_offset + INTRO_SLIDE_DISTANCE
	_layout.offset_bottom = _layout_bottom_offset + INTRO_SLIDE_DISTANCE
	_countdown_bar.visible = true
	_countdown_bar.value = 1.0
	_countdown_bar.modulate.a = 0.0

	_intro_tween = create_tween()
	_intro_tween.set_pause_mode(Tween.TWEEN_PAUSE_PROCESS)
	_intro_tween.set_ignore_time_scale(true)
	_intro_tween.tween_interval(INTRO_DELAY)
	_intro_tween.tween_callback(
		Callable(self, "_animate_intro").bind(transition_token, serial)
	)


func _apply_prompt(prompt: Dictionary) -> void:
	var use_peek_keys: bool = bool(prompt["peek"])
	_narrative_label.text = str(prompt["narrative"])
	_hold_label.text = "HOLD"
	_key_label.text = str(prompt["key"])
	_action_label.text = str(prompt["action"])
	_peek_separator.visible = use_peek_keys
	_peek_right_keycap.visible = use_peek_keys
	if use_peek_keys:
		_peek_separator.text = "/"
		_peek_right_key_label.text = "E"
		_keycap.custom_minimum_size.x = 42.0
		_peek_right_keycap.custom_minimum_size.x = 42.0
	else:
		var key_text: String = str(prompt["key"])
		_keycap.custom_minimum_size.x = 64.0 if key_text == "CTRL" else 60.0


func _animate_intro(transition_token: int, serial: int) -> void:
	if serial != _transition_serial:
		return
	_intro_tween = create_tween()
	_intro_tween.set_pause_mode(Tween.TWEEN_PAUSE_PROCESS)
	_intro_tween.set_ignore_time_scale(true)
	_intro_tween.set_trans(Tween.TRANS_CUBIC)
	_intro_tween.set_ease(Tween.EASE_OUT)
	_intro_tween.set_parallel(true)
	_intro_tween.tween_property(_layout, "modulate:a", 1.0, INTRO_FADE_DURATION)
	_intro_tween.tween_property(_layout, "offset_top", _layout_top_offset, INTRO_FADE_DURATION)
	_intro_tween.tween_property(_layout, "offset_bottom", _layout_bottom_offset, INTRO_FADE_DURATION)
	_intro_tween.set_parallel(false)
	_intro_tween.tween_callback(
		Callable(self, "_on_intro_finished").bind(transition_token, serial)
	)


func _on_intro_finished(transition_token: int, serial: int) -> void:
	if serial == _transition_serial:
		prompt_revealed.emit(transition_token)


func show_countdown() -> void:
	_countdown_bar.modulate.a = 1.0


func set_countdown_fraction(value: float) -> void:
	_countdown_bar.value = clampf(value, 0.0, 1.0)


func animate_out(duration: float) -> void:
	_kill_tween(_intro_tween)
	_kill_tween(_exit_tween)
	_transition_serial += 1
	_exit_tween = create_tween()
	_exit_tween.set_pause_mode(Tween.TWEEN_PAUSE_PROCESS)
	_exit_tween.set_ignore_time_scale(true)
	_exit_tween.set_trans(Tween.TRANS_SINE)
	_exit_tween.set_ease(Tween.EASE_IN_OUT)
	_exit_tween.tween_property(_layout, "modulate:a", 0.0, duration)


func reset() -> void:
	_kill_tween(_intro_tween)
	_kill_tween(_exit_tween)
	_transition_serial += 1
	_layout.modulate.a = 1.0
	_layout.visible = false
	_layout.offset_top = _layout_top_offset
	_layout.offset_bottom = _layout_bottom_offset
	_countdown_bar.visible = false
	_countdown_bar.modulate.a = 0.0
	_countdown_bar.value = 1.0


func _kill_tween(tween: Tween) -> void:
	if tween != null and tween.is_running():
		tween.kill()
