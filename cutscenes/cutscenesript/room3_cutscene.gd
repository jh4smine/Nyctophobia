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
	monitoring = false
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
	var enemy_was_physics_processing := enemy.is_physics_processing()
	var chase_brain_was_physics_processing := chase_brain != null and chase_brain.is_physics_processing()
	var perception_was_physics_processing := perception != null and perception.is_physics_processing()
	var perception_was_monitoring := perception != null and perception.monitoring
	enemy.set_physics_process(false)
	if chase_brain != null:
		chase_brain.set_physics_process(false)
	if perception != null:
		perception.set_physics_process(false)
		perception.set_deferred(&"monitoring", false)
	if chase_brain != null and chase_brain.has_method(&"reset_for_scripted_cutscene"):
		chase_brain.call(&"reset_for_scripted_cutscene")
	if enemy is CharacterBody3D:
		(enemy as CharacterBody3D).velocity = Vector3.ZERO
	if _enemy_start != null:
		enemy.global_position = _enemy_start.global_position
	enemy.visible = true

	if _peek_point != null:
		var cam_tween := create_tween().set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
		cam_tween.tween_property(cam, "global_transform", _peek_point.global_transform, 0.7)
		await cam_tween.finished

	if _sfx != null:
		_sfx.play()

	if _enemy_pause != null:
		enemy.look_at(Vector3(_enemy_pause.global_position.x, enemy.global_position.y, _enemy_pause.global_position.z), Vector3.UP)
		var walk_in := create_tween().set_trans(Tween.TRANS_LINEAR)
		walk_in.tween_property(enemy, "global_position", _enemy_pause.global_position, 2.4)
		await walk_in.finished

	var look_tween := create_tween().set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	look_tween.tween_property(enemy, "rotation:y", enemy.rotation.y + deg_to_rad(35.0), 0.6)
	await get_tree().create_timer(1.4).timeout

	var seq := _resolve_basement_sequence()
	if seq != null and seq.has_method(&"on_room3_peek_cutscene_done"):
		await seq.call(&"on_room3_peek_cutscene_done")
	else:
		await Captions.show_caption(fallback_peek_caption, 2.0)

	if _enemy_exit != null:
		enemy.look_at(Vector3(_enemy_exit.global_position.x, enemy.global_position.y, _enemy_exit.global_position.z), Vector3.UP)
		var walk_out := create_tween().set_trans(Tween.TRANS_LINEAR)
		walk_out.tween_property(enemy, "global_position", _enemy_exit.global_position, 2.2)
		await walk_out.finished

	if _sfx != null:
		_sfx.stop()

	if _peek_point != null and saved_cam_parent is Node3D:
		var target_global: Transform3D = (saved_cam_parent as Node3D).global_transform * saved_cam_transform
		var return_tween := create_tween().set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
		return_tween.tween_property(cam, "global_transform", target_global, 0.6)
		await return_tween.finished
		cam.transform = saved_cam_transform

	player.set_physics_process(true)
	player.set_process_unhandled_input(true)
	if player.has_method(&"set_room3_cutscene_active"):
		player.call(&"set_room3_cutscene_active", false)
	if enemy is CharacterBody3D:
		(enemy as CharacterBody3D).velocity = Vector3.ZERO
	enemy.set_physics_process(enemy_was_physics_processing)
	if chase_brain != null:
		chase_brain.set_physics_process(chase_brain_was_physics_processing)
	if perception != null:
		perception.set_physics_process(perception_was_physics_processing)
		perception.set_deferred(&"monitoring", perception_was_monitoring)

	if seq == null or not seq.has_method(&"on_room3_peek_cutscene_done"):
		await Captions.show_caption(fallback_after_peek_caption, 2.2)
		Captions.show_task(fallback_battery_task)
