extends Area3D

@export var player_path: NodePath
@export var enemy_path: NodePath
@export var peek_point_path: NodePath
@export var enemy_start_path: NodePath
@export var enemy_pause_path: NodePath
@export var enemy_exit_path: NodePath

@export var enemy_node_name: String = "Enemy"
@export var fallback_peek_caption: String = "What is that thing... My flashlight won't last long down here."
@export var fallback_after_peek_caption: String = "I need to find those batteries quietly before it spots me."
@export var fallback_battery_task: String = "Task: Find scattered batteries"

const CAM_PEEK_DURATION: float = 0.7
const WALK_IN_DURATION: float = 2.4
const PAUSE_LOOK_TURN_DURATION: float = 0.6
const PAUSE_WAIT_DURATION: float = 1.4
const WALK_OUT_DURATION: float = 2.2
const CAM_RETURN_DURATION: float = 0.6
const WALK_REFERENCE_SPEED: float = 2.0

@onready var _peek_point: Marker3D = get_node_or_null(peek_point_path)
@onready var _enemy_start: Marker3D = get_node_or_null(enemy_start_path)
@onready var _enemy_pause: Marker3D = get_node_or_null(enemy_pause_path)
@onready var _enemy_exit: Marker3D = get_node_or_null(enemy_exit_path)
@onready var _sfx: AudioStreamPlayer3D = get_node_or_null("EnemyFootstepSFX")

var _triggered: bool = false


func _ready() -> void:
	body_entered.connect(_on_body_entered)


func _on_body_entered(body: Node3D) -> void:
	if _triggered:
		return
	var player := _resolve_player(body)
	if player == null:
		return
	_triggered = true
	set_deferred(&"monitoring", false)
	_play_peek_cutscene(player)


func _resolve_player(body: Node3D) -> Node3D:
	if not player_path.is_empty():
		var explicit_player := get_node_or_null(player_path) as Node3D
		if explicit_player != null and body == explicit_player:
			return explicit_player
	if body.is_in_group(&"player") or body.name.to_lower().contains("player"):
		return body
	return null


func _resolve_enemy() -> Node3D:
	if not enemy_path.is_empty():
		var explicit_enemy := get_node_or_null(enemy_path) as Node3D
		if explicit_enemy != null:
			return explicit_enemy
	var root := get_tree().current_scene
	if root == null:
		return null
	var by_group := get_tree().get_first_node_in_group(&"enemy") as Node3D
	if by_group != null:
		return by_group
	return root.find_child(enemy_node_name, true, false) as Node3D


func _resolve_basement_sequence() -> Node:
	var root := get_tree().current_scene
	if root == null:
		return null
	return root.find_child("BasementSequence", true, false)


func _set_enemy_cutscene_animation(
	enemy: Node3D,
	visual_animator: Node,
	anim_name: StringName,
	anim_speed: float = 1.0,
	blend_seconds: float = 0.12
) -> void:
	if not is_instance_valid(enemy):
		return
	if is_instance_valid(visual_animator) and visual_animator.has_method(&"set_scripted_animation"):
		visual_animator.call(&"set_scripted_animation", anim_name, anim_speed, blend_seconds)
		return
	var animated_visual := enemy.get_node_or_null("AnimatedVisual")
	var anim_player := (animated_visual if animated_visual != null else enemy).find_child("AnimationPlayer", true, false) as AnimationPlayer
	if anim_player != null and anim_player.has_animation(anim_name):
		if not anim_player.is_playing() or anim_player.current_animation != anim_name:
			anim_player.play(anim_name, blend_seconds)
		anim_player.speed_scale = anim_speed


func _move_enemy_segment(
	enemy: Node3D,
	visual_animator: Node,
	target_marker: Marker3D,
	duration: float
) -> void:
	if target_marker == null or not is_instance_valid(enemy):
		return
	var target_pos: Vector3 = target_marker.global_position
	var look_target := Vector3(target_pos.x, enemy.global_position.y, target_pos.z)
	if enemy.global_position.distance_squared_to(look_target) > 0.0001:
		enemy.look_at(look_target, Vector3.UP)
	var horizontal_distance: float = Vector2(
		target_pos.x - enemy.global_position.x,
		target_pos.z - enemy.global_position.z
	).length()
	var move_speed: float = horizontal_distance / maxf(duration, 0.01)
	var walk_anim_speed: float = (
		float(visual_animator.call(&"get_walk_speed_scale_for_speed", move_speed))
		if is_instance_valid(visual_animator) and visual_animator.has_method(&"get_walk_speed_scale_for_speed")
		else maxf(move_speed / WALK_REFERENCE_SPEED, 0.1)
	)
	_set_enemy_cutscene_animation(enemy, visual_animator, &"Walking", walk_anim_speed, 0.12)
	var walk_tween := create_tween().set_trans(Tween.TRANS_LINEAR)
	walk_tween.tween_property(enemy, "global_position", target_pos, duration)
	await walk_tween.finished
	if is_instance_valid(enemy):
		_set_enemy_cutscene_animation(enemy, visual_animator, &"Idle", 1.0, 0.15)


func _play_peek_cutscene(player: Node3D) -> void:
	var cam := get_viewport().get_camera_3d()
	var enemy := _resolve_enemy()

	if cam == null or enemy == null:
		push_warning("Room3Cutscene: Missing active Camera3D or Enemy node.")
		return

	if player.has_method(&"set_room3_cutscene_active"):
		player.call(&"set_room3_cutscene_active", true)
	# Keep the player's reached hide position. The Area3D origin is at floor
	# height for overlap detection, not at the CharacterBody3D root height.
	if player is CharacterBody3D:
		(player as CharacterBody3D).velocity = Vector3.ZERO
	player.set_physics_process(false)
	player.set_process_unhandled_input(false)

	var saved_cam_parent := cam.get_parent()
	var saved_cam_transform := cam.transform

	var chase_brain := enemy.get_node_or_null("ChaseBrain")
	var perception := enemy.get_node_or_null("Perception") as Area3D
	var visual_animator := enemy.get_node_or_null("VisualAnimator")
	var enemy_was_physics_processing := enemy.is_physics_processing()
	var chase_brain_was_physics_processing := chase_brain != null and chase_brain.is_physics_processing()
	var perception_was_physics_processing := perception != null and perception.is_physics_processing()
	var perception_was_monitoring := perception != null and perception.monitoring
	var visual_animator_was_processing := visual_animator != null and visual_animator.is_processing()
	enemy.set_physics_process(false)
	if chase_brain != null:
		chase_brain.set_physics_process(false)
	if perception != null:
		perception.set_physics_process(false)
		perception.set_deferred(&"monitoring", false)
		if perception.has_method(&"reset_for_scripted_cutscene"):
			perception.call(&"reset_for_scripted_cutscene")
	if chase_brain != null and chase_brain.has_method(&"reset_for_scripted_cutscene"):
		chase_brain.call(&"reset_for_scripted_cutscene")
	if enemy is CharacterBody3D:
		(enemy as CharacterBody3D).velocity = Vector3.ZERO
	if _enemy_start != null:
		enemy.global_position = _enemy_start.global_position
	enemy.visible = true
	_set_enemy_cutscene_animation(enemy, visual_animator, &"Idle", 1.0, 0.1)

	if _peek_point != null:
		var cam_tween := create_tween().set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
		cam_tween.tween_property(cam, "global_transform", _peek_point.global_transform, CAM_PEEK_DURATION)
		await cam_tween.finished
		if not is_inside_tree() or not is_instance_valid(enemy) or not is_instance_valid(player):
			return

	if _sfx != null:
		_sfx.play()

	if _enemy_pause != null:
		await _move_enemy_segment(enemy, visual_animator, _enemy_pause, WALK_IN_DURATION)
		if not is_inside_tree() or not is_instance_valid(enemy) or not is_instance_valid(player):
			return

	var look_tween := create_tween().set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	look_tween.tween_property(enemy, "rotation:y", enemy.rotation.y + deg_to_rad(35.0), PAUSE_LOOK_TURN_DURATION)
	await get_tree().create_timer(PAUSE_WAIT_DURATION).timeout
	if not is_inside_tree() or not is_instance_valid(enemy) or not is_instance_valid(player):
		return

	var seq := _resolve_basement_sequence()
	if seq != null and seq.has_method(&"on_room3_peek_cutscene_done"):
		await seq.call(&"on_room3_peek_cutscene_done")
	else:
		await Captions.show_caption(fallback_peek_caption, 2.0)
	if not is_inside_tree() or not is_instance_valid(enemy) or not is_instance_valid(player):
		return

	if _enemy_exit != null:
		await _move_enemy_segment(enemy, visual_animator, _enemy_exit, WALK_OUT_DURATION)
		if not is_inside_tree() or not is_instance_valid(enemy) or not is_instance_valid(player):
			return

	if _sfx != null:
		_sfx.stop()

	if _peek_point != null and is_instance_valid(cam) and is_instance_valid(saved_cam_parent) and saved_cam_parent is Node3D:
		var target_global: Transform3D = (saved_cam_parent as Node3D).global_transform * saved_cam_transform
		var return_tween := create_tween().set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
		return_tween.tween_property(cam, "global_transform", target_global, CAM_RETURN_DURATION)
		await return_tween.finished
		if not is_inside_tree() or not is_instance_valid(enemy) or not is_instance_valid(player):
			return
		cam.transform = saved_cam_transform

	player.set_physics_process(true)
	player.set_process_unhandled_input(true)
	if player.has_method(&"set_room3_cutscene_active"):
		player.call(&"set_room3_cutscene_active", false)
	if enemy is CharacterBody3D:
		(enemy as CharacterBody3D).velocity = Vector3.ZERO
	if is_instance_valid(visual_animator):
		if visual_animator_was_processing and visual_animator.has_method(&"clear_scripted_animation"):
			visual_animator.call(&"clear_scripted_animation")
		else:
			visual_animator.set_process(visual_animator_was_processing)
	enemy.set_physics_process(enemy_was_physics_processing)
	if chase_brain != null:
		chase_brain.set_physics_process(chase_brain_was_physics_processing)
		if chase_brain_was_physics_processing and chase_brain.has_method(&"resume_patrol_after_scripted_cutscene"):
			chase_brain.call(&"resume_patrol_after_scripted_cutscene")
	if perception != null:
		perception.set_physics_process(perception_was_physics_processing)
		perception.set_deferred(&"monitoring", perception_was_monitoring)

	if seq == null or not seq.has_method(&"on_room3_peek_cutscene_done"):
		await Captions.show_caption(fallback_after_peek_caption, 2.2)
		Captions.show_task(fallback_battery_task)
