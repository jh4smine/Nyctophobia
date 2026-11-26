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

var _scripted_animation_active: bool = false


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


## Called by EnemyCatchDeath to stop locomotion updates while keeping or driving animation.
func freeze() -> void:
	set_death_pose(RUN_ANIMATION, 1.15, 0.08)


## Called by EnemyCatchDeath to switch poses cleanly across death-sequence phases.
func set_death_pose(anim_name: StringName, anim_speed: float = 1.0, blend_seconds: float = 0.12) -> void:
	set_scripted_animation(anim_name, anim_speed, blend_seconds)


## Overrides velocity-driven locomotion animation during scripted sequences such as cutscenes.
func set_scripted_animation(anim_name: StringName, anim_speed: float = 1.0, blend_seconds: float = 0.12) -> void:
	_scripted_animation_active = true
	set_process(false)
	_play_animation(anim_name, anim_speed, blend_seconds)


## Restores velocity-driven locomotion animation after a scripted sequence.
func clear_scripted_animation() -> void:
	_scripted_animation_active = false
	set_process(true)
	_update_animation()


## Returns the walk playback speed scale matching a scripted horizontal move speed.
func get_walk_speed_scale_for_speed(horizontal_speed: float) -> float:
	return maxf(horizontal_speed / WALK_ANIMATION_REFERENCE_SPEED, 0.1)


func _play_animation(anim_name: StringName, anim_speed: float, blend_seconds: float = -1.0) -> void:
	if _animation_player == null:
		return
	if not _animation_player.has_animation(anim_name):
		return
	if not _animation_player.is_playing() or _animation_player.current_animation != anim_name:
		_animation_player.play(anim_name, blend_seconds)
	_animation_player.speed_scale = anim_speed


func _update_animation() -> void:
	if _scripted_animation_active or _animation_player == null or _enemy == null:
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

	var reference_speed: float = RUN_ANIMATION_REFERENCE_SPEED if next_animation == RUN_ANIMATION else WALK_ANIMATION_REFERENCE_SPEED
	var anim_speed: float = maxf(horizontal_speed / reference_speed, 0.1) if next_animation != IDLE_ANIMATION else 1.0
	_play_animation(next_animation, anim_speed)
