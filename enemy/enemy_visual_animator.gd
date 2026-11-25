extends Node

## Selects the crawler's locomotion clip from the enemy's current movement state.
const IDLE_ANIMATION: StringName = &"Idle"
const WALK_ANIMATION: StringName = &"Walking"
const RUN_ANIMATION: StringName = &"Running"
const RUN_SPEED_THRESHOLD: float = 2.45
const WALK_ANIMATION_REFERENCE_SPEED: float = 2.0
const RUN_ANIMATION_REFERENCE_SPEED: float = 3.2

@onready var _enemy: CharacterBody3D = get_parent() as CharacterBody3D
@onready var _chase_brain: Node = get_node_or_null("../ChaseBrain")
@onready var _animation_player: AnimationPlayer = _find_animation_player()


func _ready() -> void:
	if _enemy == null:
		push_error("Enemy visual animator needs to be a child of a CharacterBody3D.")
		set_process(false)
		return
	if _animation_player == null:
		push_error("Enemy animated visual is missing its AnimationPlayer.")
		set_process(false)
		return
	_update_animation()


func _process(_delta: float) -> void:
	_update_animation()


func _find_animation_player() -> AnimationPlayer:
	var animated_visual: Node = get_node_or_null("../AnimatedVisual")
	if animated_visual == null:
		return null
	return animated_visual.find_child("AnimationPlayer", true, false) as AnimationPlayer


func _update_animation() -> void:
	if _animation_player == null or _enemy == null:
		return
	var horizontal_speed: float = Vector2(_enemy.velocity.x, _enemy.velocity.z).length()
	var next_animation: StringName = IDLE_ANIMATION
	if horizontal_speed > 0.12:
		var state_name: String = ""
		if _chase_brain != null and _chase_brain.has_method(&"get_state_name"):
			state_name = str(_chase_brain.call(&"get_state_name"))
		if state_name == "CHASE" or horizontal_speed >= RUN_SPEED_THRESHOLD:
			next_animation = RUN_ANIMATION
		else:
			next_animation = WALK_ANIMATION

	if not _animation_player.has_animation(next_animation):
		return
	if _animation_player.current_animation != next_animation:
		_animation_player.play(next_animation)
	var reference_speed: float = RUN_ANIMATION_REFERENCE_SPEED if next_animation == RUN_ANIMATION else WALK_ANIMATION_REFERENCE_SPEED
	_animation_player.speed_scale = maxf(horizontal_speed / reference_speed, 0.1) if next_animation != IDLE_ANIMATION else 1.0
