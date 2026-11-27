extends Node

@export var trigger: Area3D
@export var enemy: Node3D
@export var matthias: Node3D
@export var enemy_cam: Camera3D
@export var enemy_run_start: Node3D
@export var enemy_run_end: Node3D
@export var final_door: Node
@export var final_door_name: String = ""
@export var fade_rect: ColorRect

@export var enemy_run_anim: StringName = &""
@export var footsteps_sfx: AudioStreamPlayer3D
@export var rumble_sfx: AudioStreamPlayer
@export var music_box_sfx: AudioStreamPlayer
@export var turn_duration: float = 2.5

var _player_light: Node3D
var _started := false


func _ready() -> void:
	if matthias == null:
		matthias = get_parent().get_node_or_null("matthias1") as Node3D
	if matthias == null:
		push_warning("HallwayCutscene: Could not find the existing matthias1 scene instance.")
	if trigger and not trigger.body_entered.is_connected(_on_body_entered):
		trigger.body_entered.connect(_on_body_entered)
	if matthias:
		matthias.hide()
	if fade_rect:
		fade_rect.color = Color.WHITE
		fade_rect.modulate.a = 0.0
		fade_rect.visible = false


func _on_body_entered(body: Node3D) -> void:
	if _started or not body.is_in_group("player"):
		return
	_started = true
	await _run_cutscene(body)


func _run_cutscene(player: Node) -> void:
	print("CUTSCENE: 1 lock")
	var player_node := player as Node3D
	var original_cam := get_viewport().get_camera_3d()
	_player_light = _find_player_flashlight(player)
	print("player flashlight: ", _player_light, " | original cam: ", original_cam)

	# the hallway's EnemyActor is an empty node, so use the real enemy instead
	if enemy == null or enemy.get_child_count() == 0:
		var real_enemy := get_tree().current_scene.find_child("Enemy", true, false) as Node3D
		if real_enemy:
			enemy = real_enemy
	print("enemy using: ", enemy)

	_lock_player(player)
	_stop_enemy_ai()
	_stop_music_and_heartbeat()
	_top_up_battery(player)
	await Captions.clear_task()

	# The markers are authored on the hallway floor. Using the player's body
	# origin here can lift the enemy into the ceiling when the player is airborne.
	var floor_point := _hallway_floor_point()
	var start_pos := enemy_run_start.global_position
	var end_pos := enemy_run_end.global_position
	start_pos.y = floor_point.y
	end_pos.y = floor_point.y
	print("start_pos=", start_pos, " end_pos=", end_pos)

	print("CUTSCENE: 2 enemy run")
	_set_light(true)
	if enemy:
		enemy.global_position = start_pos
		enemy.look_at(Vector3(end_pos.x, start_pos.y, end_pos.z), Vector3.UP)
		enemy.show()
		print("enemy pos=", enemy.global_position, " children=", enemy.get_child_count())
	_play_enemy_run_anim()
	if enemy_cam:
		enemy_cam.make_current()
	_start_audio(rumble_sfx, -24.0)
	_start_audio(footsteps_sfx, -18.0)
	if enemy:
		var run := create_tween()
		run.set_parallel(true)
		run.tween_property(enemy, "global_position", end_pos, 4.0)
		if rumble_sfx:
			run.tween_property(rumble_sfx, "volume_db", -4.0, 4.0)
		if footsteps_sfx:
			run.tween_property(footsteps_sfx, "volume_db", 0.0, 4.0)
		await run.finished
	else:
		await get_tree().create_timer(4.0).timeout

	print("CUTSCENE: 3 player turn")
	_stop_audio(footsteps_sfx)
	_stop_audio(rumble_sfx)
	if original_cam:
		original_cam.make_current()
	_set_light(true)
	if player_node:
		await _turn_player_towards(player_node, end_pos, turn_duration)
	await get_tree().create_timer(1.0).timeout

	print("CUTSCENE: 4 change")
	await _flicker_light()
	if enemy:
		enemy.hide()
	if matthias:
		# Keep the editor-authored position and render the model as a solid silhouette.
		matthias.show()
		_set_3d_hierarchy_visible(matthias)
		var visible_meshes: Array[MeshInstance3D] = []
		_collect_meshes(matthias, visible_meshes)
		_make_silhouette()
		print("Matthias instance=", matthias.get_path(), " mesh_count=", visible_meshes.size(), " world_pos=", matthias.global_position)
		print("matthias pos=", matthias.global_position, " visible=", matthias.visible)
		print("player pos=", player_node.global_position)
	await get_tree().create_timer(0.5).timeout
	_set_light(true)

	print("CUTSCENE: 5 captions")
	await Captions.show_caption("Matthias...", 3.0)
	await get_tree().create_timer(0.5).timeout

	print("CUTSCENE: 6 fade")
	_start_audio(music_box_sfx, -6.0)
	await Captions.show_caption("I'm sorry I never came back.", 2.5)
	await get_tree().create_timer(1.0).timeout

	print("CUTSCENE: 7 exit")
	_unlock_final_door()
	if fade_rect:
		fade_rect.visible = true
		fade_rect.color = Color.WHITE
		fade_rect.modulate.a = 0.0
		var f := create_tween()
		f.tween_property(fade_rect, "modulate:a", 1.0, 2.0)
		await f.finished


func _hallway_floor_point() -> Vector3:
	# Inspector coordinates are local to hallway_shell. Convert the supplied
	# floor point through its parent transforms to the running scene's space.
	var hallway_shell := get_parent().get_node_or_null("hallway_shell") as Node3D
	if hallway_shell:
		return hallway_shell.to_global(Vector3(16.594, 1.05, -11.791))
	return enemy_run_end.global_position


func _turn_player_towards(player: Node3D, target: Vector3, duration: float) -> void:
	var dir := target - player.global_position
	dir.y = 0.0
	if dir.length() < 0.05:
		return
	var head := player.find_child("Head", true, false) as Node3D
	if head:
		head.rotation.x = 0.0
	var target_yaw := atan2(-dir.x, -dir.z)
	var start_yaw := player.global_rotation.y
	var elapsed := 0.0
	while elapsed < duration:
		elapsed += get_process_delta_time()
		var t := clampf(elapsed / duration, 0.0, 1.0)
		var eased := t * t * (3.0 - 2.0 * t)
		player.global_rotation.y = lerp_angle(start_yaw, target_yaw, eased)
		await get_tree().process_frame
	player.global_rotation.y = target_yaw


func _find_player_flashlight(player: Node) -> Node3D:
	var path := "Head/CameraEffectsPivot/Camera/FlashlightMotionPivot/FlashlightLocomotionPivot/FlashlightStrafePivot/FlashlightCollisionPivot/FlashlightPhysicalPivot/Flashlight/Light"
	var light := player.get_node_or_null(path) as Node3D
	if light:
		return light
	var fl := player.find_child("Flashlight", true, false)
	if fl:
		var flashlight_light := fl.get_node_or_null("Light") as Node3D
		if flashlight_light:
			return flashlight_light
	# Fallback for player scenes without a flashlight node: put a real spotlight
	# on the active camera so its beam follows the player during the cutscene.
	var camera := get_viewport().get_camera_3d()
	if camera:
		var spotlight := SpotLight3D.new()
		spotlight.name = "HallwayCutsceneFlashlight"
		spotlight.light_energy = 4.0
		spotlight.spot_range = 12.0
		spotlight.spot_angle = 35.0
		camera.add_child(spotlight)
		return spotlight
	return null


func _set_light(on: bool) -> void:
	if _player_light:
		_player_light.visible = on


func _flicker_light() -> void:
	if not _player_light:
		return
	for i in 4:
		_player_light.visible = false
		await get_tree().create_timer(0.07).timeout
		_player_light.visible = true
		await get_tree().create_timer(0.09).timeout
	_player_light.visible = false


func _top_up_battery(player: Node) -> void:
	if "current_battery" in player and "max_battery" in player:
		player.set("current_battery", player.get("max_battery"))


func _lock_player(player: Node) -> void:
	if not player:
		return
	player.set_physics_process(false)
	player.set_process(false)
	player.set_process_input(false)
	player.set_process_unhandled_input(false)
	if player.has_method("set_movement_locked"):
		player.call("set_movement_locked", true)


func _stop_enemy_ai() -> void:
	if not enemy:
		return
	enemy.set_physics_process(false)
	enemy.set_process(false)
	var nav_agent := enemy.find_child("*NavigationAgent*", true, false) as NavigationAgent3D
	if nav_agent:
		nav_agent.target_position = enemy.global_position
		nav_agent.velocity = Vector3.ZERO


func _play_enemy_run_anim() -> void:
	if not enemy or enemy_run_anim == &"":
		return
	var anim_player := enemy.find_child("*AnimationPlayer*", true, false) as AnimationPlayer
	if anim_player and anim_player.has_animation(enemy_run_anim):
		anim_player.play(enemy_run_anim)


func _stop_music_and_heartbeat() -> void:
	for node in get_tree().get_nodes_in_group("cutscene_mute"):
		if node is AudioStreamPlayer:
			(node as AudioStreamPlayer).stop()
		elif node is AudioStreamPlayer3D:
			(node as AudioStreamPlayer3D).stop()
	for node_name in ["Music", "BackgroundMusic", "Heartbeat", "HeartbeatPlayer", "HeartbeatSFX"]:
		var audio_node := get_tree().current_scene.find_child(node_name, true, false) if get_tree().current_scene else null
		if audio_node and audio_node.has_method("stop"):
			audio_node.call("stop")


func _collect_meshes(node: Node, out: Array[MeshInstance3D]) -> void:
	if node is MeshInstance3D:
		out.append(node)
	for child in node.get_children():
		_collect_meshes(child, out)


func _set_3d_hierarchy_visible(node: Node) -> void:
	if node is Node3D:
		(node as Node3D).visible = true
	for child in node.get_children():
		_set_3d_hierarchy_visible(child)


func _make_silhouette() -> void:
	if not matthias:
		return
	var silhouette_material := StandardMaterial3D.new()
	silhouette_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	silhouette_material.albedo_color = Color.BLACK
	var meshes: Array[MeshInstance3D] = []
	_collect_meshes(matthias, meshes)
	for mesh: MeshInstance3D in meshes:
		mesh.material_override = silhouette_material


func _unlock_final_door() -> void:
	var door_node: Node = final_door
	if door_node == null and final_door_name != "" and get_tree().current_scene:
		door_node = get_tree().current_scene.find_child(final_door_name, true, false)
	if not door_node:
		return
	if door_node.has_method("unlock_door"):
		door_node.call("unlock_door")
	elif door_node.has_method("open_door"):
		door_node.call("open_door")
	elif "locked" in door_node:
		door_node.set("locked", false)


func _start_audio(audio: Node, start_db: float) -> void:
	if audio == null:
		return
	if "volume_db" in audio:
		audio.volume_db = start_db
	if audio.has_method("play"):
		audio.call("play")


func _stop_audio(audio: Node) -> void:
	if audio and audio.has_method("stop"):
		audio.call("stop")
