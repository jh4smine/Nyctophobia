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
@export var turn_duration: float = 1.9

const BULLETIN_FONT_PATH := "res://assets/UI/font/bulletinV1.ttf"
const HORROR_SHADER_PATH := "res://player/first_chase_sprint_tutorial.gdshader"
const ENEMY_SCENE_PATH := "res://scenes/enemy.tscn"

const SFX_BASS_DROP := "res://assets/sounds/bass_drop.mp3"
const SFX_HEARTBEAT := "res://assets/sounds/intense_heartbeat.mp3"
const SFX_PANTING := "res://assets/sounds/Panting.mp3"
const SFX_CRAWLER_MOVE := "res://assets/sounds/enemy/chase/Fiddlesticks_FloraFatalis_MoveLong_1.ogg"
const SFX_ENEMY_WHISPER := "res://assets/sounds/enemy/enemy_help me.ogg"
const SFX_WALK := "res://assets/sounds/walk.mp3"
const SFX_THUD := "res://assets/sounds/door thud.mp3"
const SFX_SWITCH := "res://assets/sounds/switch .mp3"
const SFX_FLASHLIGHT_OFF := "res://assets/sounds/flashlight_off.mp3"
const SFX_AMBIANCE := "res://assets/sounds/bsmnt ambiance.mp3"
const SFX_NIGHT := "res://assets/sounds/night.mp3"

var _player_light: Node3D
var _started := false

var _cutscene_canvas: CanvasLayer
var _horror_rect: ColorRect
var _horror_material: ShaderMaterial
var _black_overlay: ColorRect

var _hallway_lights: Array[Light3D] = []
var _enemy_rim_light: OmniLight3D

var _sfx_players: Array[AudioStreamPlayer] = []
var _heartbeat_player: AudioStreamPlayer
var _ambiance_player: AudioStreamPlayer
var _panting_player: AudioStreamPlayer
var _run_steps_player: AudioStreamPlayer
var _crawler_audio_player: AudioStreamPlayer
var _night_player: AudioStreamPlayer


func _ready() -> void:
	if matthias == null:
		matthias = get_parent().get_node_or_null("matthias1") as Node3D
	if matthias:
		matthias.hide()
	if trigger and not trigger.body_entered.is_connected(_on_body_entered):
		trigger.body_entered.connect(_on_body_entered)
	if fade_rect:
		fade_rect.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		fade_rect.color = Color.BLACK
		fade_rect.modulate.a = 0.0
		fade_rect.visible = false


func _on_body_entered(body: Node3D) -> void:
	if _started or not body.is_in_group("player"):
		return
	_started = true
	if trigger:
		trigger.set_deferred(&"monitoring", false)
	await _run_cutscene(body)


func _run_cutscene(player: Node) -> void:
	var player_node := player as Node3D
	var original_cam := _resolve_player_camera(player)
	_player_light = _find_player_flashlight(player)

	_lock_player(player)
	_hide_gameplay_hud(player)
	_stop_music_and_heartbeat()
	_top_up_battery(player)
	await Captions.clear_task()
	Captions.clear_caption()

	_resolve_and_prepare_enemy()
	_prepare_cutscene_lighting()
	_build_cutscene_overlay()

	# ── 1. Sudden dread sting & creeping horror ambiance ─────────────────────
	_play_one_shot_sfx(SFX_BASS_DROP, -6.0, 0.92)
	_heartbeat_player = _start_looping_sfx(SFX_HEARTBEAT, -15.0, 1.0)
	_ambiance_player = _start_looping_sfx(SFX_AMBIANCE, -17.0, 0.92)
	_set_light(true)
	_tween_horror_shader(0.24, 0.0, 0.16, 0.45)

	# ── 2. Enemy charges down the hallway (animated + tracked camera) ────────
	var floor_y := _hallway_floor_point().y
	var start_pos := enemy_run_start.global_position if enemy_run_start else player_node.global_position - Vector3(12.0, 0.0, 0.0)
	var end_pos := enemy_run_end.global_position if enemy_run_end else player_node.global_position - Vector3(2.8, 0.0, 0.0)
	start_pos.y = _sample_floor_y(start_pos, floor_y)
	end_pos.y = _sample_floor_y(end_pos, floor_y)
	end_pos = _ensure_safe_enemy_stop_distance(player_node, end_pos, 2.15)

	if enemy:
		enemy.global_position = start_pos
		_look_at_flat(enemy, end_pos)
		enemy.show()
	_play_enemy_anim(&"Running", 1.28, 0.05)

	var saved_enemy_cam_tf := Transform3D.IDENTITY
	var saved_enemy_cam_fov := 68.5
	if enemy_cam:
		saved_enemy_cam_tf = enemy_cam.global_transform
		saved_enemy_cam_fov = enemy_cam.fov
		enemy_cam.make_current()

	_start_audio(rumble_sfx, -20.0)
	_start_audio(footsteps_sfx, -16.0)
	_crawler_audio_player = _play_sfx(SFX_CRAWLER_MOVE, -11.0, 1.02)
	_run_steps_player = _start_looping_sfx(SFX_WALK, -14.0, 0.78)

	var run_duration := 3.6
	var elapsed := 0.0
	var base_cam_origin := enemy_cam.global_position if enemy_cam else Vector3.ZERO
	while elapsed < run_duration:
		if not is_inside_tree():
			return
		var dt := get_process_delta_time()
		elapsed += dt
		var t := clampf(elapsed / run_duration, 0.0, 1.0)
		# Slight acceleration as the creature barrels toward the player.
		var move_t := pow(t, 1.25)

		if enemy:
			enemy.global_position = start_pos.lerp(end_pos, move_t)
			_look_at_flat(enemy, end_pos)

		if enemy_cam and enemy:
			var aim_target := enemy.global_position + Vector3(0.0, 1.05, 0.0)
			var to_target := aim_target - base_cam_origin
			var tremor := (0.008 + 0.020 * t)
			var cam_pos := base_cam_origin + Vector3(
				sin(elapsed * 23.0) * tremor * 0.5,
				absf(sin(elapsed * 14.0)) * tremor,
				0.0
			)
			if to_target.length_squared() > 0.01:
				var desired_basis := Basis.looking_at(to_target.normalized(), Vector3.UP)
				var current_basis := enemy_cam.global_transform.basis.orthonormalized()
				enemy_cam.global_transform = Transform3D(
					current_basis.slerp(desired_basis, clampf(dt * 5.0, 0.0, 1.0)),
					cam_pos
				)
			else:
				enemy_cam.global_position = cam_pos
			enemy_cam.fov = lerpf(saved_enemy_cam_fov, maxf(54.0, saved_enemy_cam_fov - 11.0), t)

		if _heartbeat_player and is_instance_valid(_heartbeat_player):
			_heartbeat_player.volume_db = lerpf(-15.0, -2.5, t)
		if _run_steps_player and is_instance_valid(_run_steps_player):
			_run_steps_player.volume_db = lerpf(-14.0, -2.0, t)
		if _crawler_audio_player and is_instance_valid(_crawler_audio_player):
			_crawler_audio_player.volume_db = lerpf(-11.0, -2.0, t)
		if rumble_sfx:
			rumble_sfx.volume_db = lerpf(-20.0, -4.0, t)
		if footsteps_sfx:
			footsteps_sfx.volume_db = lerpf(-16.0, 0.0, t)
		_set_horror_param(&"vignette_intensity", lerpf(0.24, 0.44, t))
		_set_horror_param(&"desaturation", lerpf(0.16, 0.28, t))

		await get_tree().process_frame

	if enemy:
		enemy.global_position = end_pos
	_stop_loop_player(_run_steps_player)
	_stop_audio(footsteps_sfx)
	_stop_audio(rumble_sfx)

	# ── 3. Slam back to player & smooth horror turn toward monster ─────────
	_play_one_shot_sfx(SFX_THUD, -3.5, 0.78)
	_play_one_shot_sfx(SFX_BASS_DROP, -5.0, 0.85)
	_pulse_radial_blur(0.24, 0.55)

	if enemy_cam:
		enemy_cam.global_transform = saved_enemy_cam_tf
		enemy_cam.fov = saved_enemy_cam_fov

	if original_cam:
		original_cam.make_current()
	_set_light(true)

	if enemy and player_node:
		_look_at_flat(enemy, player_node.global_position)
	_play_enemy_anim(&"Idle", 0.85, 0.16)

	await _screen_shake(original_cam, 0.26, 0.055)

	_panting_player = _start_looping_sfx(SFX_PANTING, -12.0, 0.86)
	if player_node:
		await _turn_player_towards(player_node, original_cam, end_pos, turn_duration)

	# Tense staredown beat with the creature in its original form.
	await _tremble_beat(original_cam, 0.65, 0.008)

	# ── 4. Dramatic synchronized flicker (monster creeps closer, stays monster) ─
	await _dramatic_flicker(player_node, end_pos)

	# Restore lights & keep the enemy in its original form (never turn black).
	_set_all_lights_energy(1.0)
	_set_light(true)
	_play_one_shot_sfx(SFX_SWITCH, -6.5, 1.05)
	_pulse_radial_blur(0.14, 0.35)
	if _enemy_rim_light and is_instance_valid(_enemy_rim_light):
		_enemy_rim_light.visible = true
		_enemy_rim_light.light_energy = 1.65

	# Soften heartbeat slightly so the final lines breathe with tragic weight.
	if _heartbeat_player and is_instance_valid(_heartbeat_player):
		var hb_soften := create_tween()
		hb_soften.tween_property(_heartbeat_player, "volume_db", -11.0, 2.0)

	# ── 5. Emotional horror captions ─────────────────────────────────────────
	await Captions.show_caption("Matthias...", 2.4)
	await _tremble_beat(original_cam, 0.45, 0.005)

	if music_box_sfx:
		_start_audio(music_box_sfx, -6.0)
	else:
		_night_player = _start_looping_sfx(SFX_NIGHT, -16.0, 0.95)
	await Captions.show_caption("I'm sorry I never came back.", 2.5)

	# Final dread close-in before straight black.
	_play_one_shot_sfx(SFX_BASS_DROP, -7.0, 0.82)
	_tween_horror_shader(0.64, 0.16, 0.55, 0.85)
	if original_cam:
		var creep_fov := create_tween()
		creep_fov.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
		creep_fov.tween_property(original_cam, "fov", maxf(54.0, original_cam.fov - 8.0), 0.9)
	await _tremble_beat(original_cam, 0.9, 0.006)

	# ── 6. Straight to solid black -> THE END -> Quote (Bulletin font) ───────
	_unlock_final_door()
	Captions.clear_caption()
	await _show_ending_text()


# ── Enemy setup & animation ──────────────────────────────────────────────────

func _resolve_and_prepare_enemy() -> void:
	if enemy == null or enemy.get_child_count() == 0:
		var root := get_tree().current_scene
		var real_enemy: Node3D = null
		if root:
			real_enemy = root.find_child("Enemy", true, false) as Node3D
		if real_enemy == null:
			real_enemy = get_tree().get_first_node_in_group(&"enemy") as Node3D
		if real_enemy:
			enemy = real_enemy
		elif enemy and ResourceLoader.exists(ENEMY_SCENE_PATH):
			var packed := load(ENEMY_SCENE_PATH) as PackedScene
			if packed:
				var spawned := packed.instantiate() as Node3D
				if spawned:
					enemy.add_child(spawned)
					enemy = spawned

	if enemy == null:
		return

	# Shut down all AI, perception, collision, and catch-death scripts cleanly
	# BEFORE restoring node processing so AnimationPlayer/Skeleton3D animate safely.
	enemy.set_physics_process(false)
	enemy.set_process(false)
	if enemy is CharacterBody3D:
		(enemy as CharacterBody3D).velocity = Vector3.ZERO

	var nav_agent := enemy.find_child("*NavigationAgent*", true, false) as NavigationAgent3D
	if nav_agent:
		nav_agent.target_position = enemy.global_position
		nav_agent.velocity = Vector3.ZERO
		nav_agent.process_mode = Node.PROCESS_MODE_DISABLED

	for child_name: String in [
		"ChaseBrain",
		"Perception",
		"FlashlightVulnerability",
		"EnemyCatchDeath",
		"ChaseAudio",
		"RepositionClue",
	]:
		var child := enemy.get_node_or_null(child_name)
		if child == null:
			continue
		if child.has_method(&"freeze"):
			child.call(&"freeze")
		if child.has_method(&"reset_for_scripted_cutscene"):
			child.call(&"reset_for_scripted_cutscene")
		if child is Area3D:
			(child as Area3D).set_deferred(&"monitoring", false)
			(child as Area3D).set_deferred(&"monitorable", false)
		child.set_physics_process(false)
		child.set_process(false)
		child.process_mode = Node.PROCESS_MODE_DISABLED

	var body_col := enemy.get_node_or_null("CollisionShape3D") as CollisionShape3D
	if body_col:
		body_col.set_deferred(&"disabled", true)

	# Re-enable processing on the enemy root so AnimationPlayer advances frames
	# even if Enemy was temporarily disabled (process_mode = 4) in main_house_2.
	enemy.process_mode = Node.PROCESS_MODE_INHERIT

	var animated_visual := enemy.get_node_or_null("AnimatedVisual") as Node3D
	if animated_visual:
		animated_visual.top_level = false
		animated_visual.visible = true
		animated_visual.process_mode = Node.PROCESS_MODE_INHERIT
	_restore_enemy_original_appearance(enemy)


func _restore_enemy_original_appearance(node: Node) -> void:
	if node is GeometryInstance3D:
		var geo := node as GeometryInstance3D
		geo.visible = true
		geo.transparency = 0.0
	if node is MeshInstance3D:
		var mesh := node as MeshInstance3D
		if mesh.material_override != null:
			mesh.material_override = null
	for child in node.get_children():
		_restore_enemy_original_appearance(child)


func _play_enemy_anim(default_anim: StringName, anim_speed: float = 1.0, blend_seconds: float = 0.12) -> void:
	if not enemy:
		return
	var anim_name := default_anim
	if default_anim == &"Running" and enemy_run_anim != &"":
		anim_name = enemy_run_anim

	var anim_player := enemy.find_child("AnimationPlayer", true, false) as AnimationPlayer
	if anim_player == null:
		anim_player = enemy.find_child("*AnimationPlayer*", true, false) as AnimationPlayer
	if anim_player:
		anim_player.process_mode = Node.PROCESS_MODE_INHERIT
		if anim_player.has_animation(anim_name):
			var anim_res := anim_player.get_animation(anim_name)
			if anim_res and anim_res.loop_mode == Animation.LOOP_NONE:
				anim_res.loop_mode = Animation.LOOP_LINEAR

	var visual_animator := enemy.find_child("VisualAnimator", true, false)
	if visual_animator == null:
		visual_animator = enemy.find_child("*visual_animator*", true, false)
	if visual_animator:
		visual_animator.process_mode = Node.PROCESS_MODE_INHERIT
		if visual_animator.has_method(&"set_scripted_animation"):
			visual_animator.call(&"set_scripted_animation", anim_name, anim_speed, blend_seconds)
			if anim_player and anim_player.is_playing():
				return

	if anim_player and anim_player.has_animation(anim_name):
		anim_player.play(anim_name, blend_seconds)
		anim_player.speed_scale = anim_speed


# ── Lighting & flicker ───────────────────────────────────────────────────────

func _prepare_cutscene_lighting() -> void:
	_hallway_lights.clear()
	var hallway_root := get_parent()
	if hallway_root:
		for node in hallway_root.find_children("*", "Light3D", true, false):
			var light := node as Light3D
			if light == null:
				continue
			if matthias and (light == matthias or matthias.is_ancestor_of(light)):
				continue
			if light.get_parent() and light.get_parent().name == "PlayerCam":
				continue
			light.visible = true
			light.light_color = Color(0.56, 0.64, 0.76, 1.0)
			light.light_energy = 1.05
			if light is OmniLight3D:
				(light as OmniLight3D).omni_range = maxf((light as OmniLight3D).omni_range, 7.0)
			_hallway_lights.append(light)

	if enemy:
		var existing_rim := enemy.get_node_or_null("CutsceneEnemyRimLight") as OmniLight3D
		if existing_rim:
			_enemy_rim_light = existing_rim
		else:
			_enemy_rim_light = OmniLight3D.new()
			_enemy_rim_light.name = "CutsceneEnemyRimLight"
			enemy.add_child(_enemy_rim_light)
		_enemy_rim_light.light_color = Color(0.84, 0.88, 0.96, 1.0)
		_enemy_rim_light.light_energy = 1.45
		_enemy_rim_light.omni_range = 3.6
		_enemy_rim_light.omni_attenuation = 1.15
		_enemy_rim_light.position = Vector3(0.0, 1.35, -0.75)
		_enemy_rim_light.visible = true


func _set_light(on: bool) -> void:
	if _player_light:
		_player_light.visible = on


func _set_all_lights_energy(scale: float) -> void:
	var on := scale > 0.05
	_set_light(on)
	for light in _hallway_lights:
		if is_instance_valid(light):
			light.visible = on
			light.light_energy = 1.05 * scale
	if _enemy_rim_light and is_instance_valid(_enemy_rim_light):
		_enemy_rim_light.visible = on
		_enemy_rim_light.light_energy = 1.45 * scale


func _dramatic_flicker(player_node: Node3D, base_pos: Vector3) -> void:
	# Phase 1: quick nervous electrical buzz flickers
	for i in 3:
		_set_all_lights_energy(0.1)
		_play_one_shot_sfx(SFX_SWITCH, -10.0, randf_range(0.92, 1.12))
		await get_tree().create_timer(0.055).timeout
		_set_all_lights_energy(1.0)
		await get_tree().create_timer(0.075).timeout

	# Phase 2: brief blackout — monster whispers and stalks slightly closer
	_set_all_lights_energy(0.0)
	_play_one_shot_sfx(SFX_FLASHLIGHT_OFF, -7.0, 0.95)
	_play_one_shot_sfx(SFX_ENEMY_WHISPER, -9.0, 0.92)
	_pulse_radial_blur(0.20, 0.35)
	if enemy and player_node:
		var toward_player := player_node.global_position - base_pos
		toward_player.y = 0.0
		if toward_player.length() > 1.7:
			var creep_pos := base_pos + toward_player.normalized() * 0.65
			creep_pos.y = base_pos.y
			_play_enemy_anim(&"Walking", 1.1, 0.05)
			var creep := create_tween()
			creep.tween_property(enemy, "global_position", creep_pos, 0.24)
			await creep.finished
			_play_enemy_anim(&"Idle", 0.78, 0.08)
		else:
			await get_tree().create_timer(0.24).timeout
	else:
		await get_tree().create_timer(0.24).timeout

	_set_all_lights_energy(1.15)
	_play_one_shot_sfx(SFX_SWITCH, -6.0, 1.0)
	await get_tree().create_timer(0.12).timeout

	# Phase 3: frantic strobing before stabilizing
	for i in 4:
		_set_all_lights_energy(0.05)
		await get_tree().create_timer(0.035).timeout
		_set_all_lights_energy(1.0)
		await get_tree().create_timer(0.045).timeout

	_set_all_lights_energy(0.0)
	_play_one_shot_sfx(SFX_THUD, -8.0, 0.72)
	await get_tree().create_timer(0.28).timeout


# ── Player & camera helpers ──────────────────────────────────────────────────

func _resolve_player_camera(player: Node) -> Camera3D:
	if player:
		var cam := player.get_node_or_null("Head/CameraEffectsPivot/Camera") as Camera3D
		if cam:
			return cam
	return get_viewport().get_camera_3d()


func _turn_player_towards(player: Node3D, cam: Camera3D, target: Vector3, duration: float) -> void:
	var dir := target - player.global_position
	dir.y = 0.0
	if dir.length() < 0.05:
		return

	var target_yaw := atan2(-dir.x, -dir.z)
	var current_yaw := player.global_rotation.y
	var shortest_yaw := current_yaw + wrapf(target_yaw - current_yaw, -PI, PI)

	var head := player.get_node_or_null("Head") as Node3D
	var cam_pivot := player.get_node_or_null("Head/CameraEffectsPivot") as Node3D

	var turn_tween := create_tween()
	turn_tween.set_parallel(true)
	turn_tween.set_trans(Tween.TRANS_CUBIC)
	turn_tween.set_ease(Tween.EASE_IN_OUT)
	turn_tween.tween_property(player, "global_rotation:y", shortest_yaw, duration)

	if head:
		var shortest_head_y := head.rotation.y + wrapf(0.0 - head.rotation.y, -PI, PI)
		turn_tween.tween_property(head, "rotation:x", deg_to_rad(-2.0), duration * 0.8)
		turn_tween.tween_property(head, "rotation:y", shortest_head_y, duration * 0.8)
	if cam_pivot:
		turn_tween.tween_property(cam_pivot, "rotation", Vector3.ZERO, duration * 0.8)
	if cam:
		# Tighten wide gameplay FOV smoothly so the monster reads crisply in frame.
		var target_fov := minf(cam.fov, 82.0)
		turn_tween.tween_property(cam, "fov", target_fov, duration)

	await turn_tween.finished


func _find_player_flashlight(player: Node) -> Node3D:
	if player:
		var mount := player.get_node_or_null("Head/CameraEffectsPivot/Camera/FlashlightMotionPivot/FlashlightLocomotionPivot/FlashlightStrafePivot/FlashlightCollisionPivot/FlashlightPhysicalPivot/Flashlight") as Node3D
		if mount:
			mount.visible = true
		if "_flashlight_light_user_visible" in player:
			player.set("_flashlight_light_user_visible", true)
		var path := "Head/CameraEffectsPivot/Camera/FlashlightMotionPivot/FlashlightLocomotionPivot/FlashlightStrafePivot/FlashlightCollisionPivot/FlashlightPhysicalPivot/Flashlight/Light"
		var light := player.get_node_or_null(path) as SpotLight3D
		if light:
			light.light_energy = maxf(light.light_energy, 1.4)
			return light
		var fl := player.find_child("Flashlight", true, false)
		if fl:
			var flashlight_light := fl.get_node_or_null("Light") as SpotLight3D
			if flashlight_light:
				flashlight_light.light_energy = maxf(flashlight_light.light_energy, 1.4)
				return flashlight_light

	var camera := _resolve_player_camera(player)
	if camera:
		var spotlight := SpotLight3D.new()
		spotlight.name = "HallwayCutsceneFlashlight"
		spotlight.light_energy = 4.0
		spotlight.spot_range = 14.0
		spotlight.spot_angle = 45.0
		camera.add_child(spotlight)
		return spotlight
	return null


func _top_up_battery(player: Node) -> void:
	if player and "current_battery" in player and "max_battery" in player:
		player.set("current_battery", player.get("max_battery"))


func _lock_player(player: Node) -> void:
	if not player:
		return
	var tutorial := player.get_node_or_null("FirstChaseSprintTutorial")
	if tutorial and tutorial.has_method(&"cancel_tutorial"):
		tutorial.call(&"cancel_tutorial")
	Engine.time_scale = 1.0

	if player.has_method(&"freeze_for_death"):
		player.call(&"freeze_for_death")
	if player is CharacterBody3D:
		(player as CharacterBody3D).velocity = Vector3.ZERO
	player.set_physics_process(false)
	player.set_process(false)
	player.set_process_input(false)
	player.set_process_unhandled_input(false)
	if player.has_method(&"set_movement_locked"):
		player.call(&"set_movement_locked", true)


func _hide_gameplay_hud(player: Node) -> void:
	if player:
		var prompt := player.get_node_or_null("InteractionPrompt") as CanvasLayer
		if prompt:
			prompt.visible = false
	var scene := get_tree().current_scene
	if scene:
		var battery_meter := scene.find_child("BatteryMeter", true, false) as CanvasLayer
		if battery_meter:
			battery_meter.visible = false


func _screen_shake(cam: Camera3D, duration: float, intensity: float) -> void:
	if cam == null:
		return
	var original_h := cam.h_offset
	var original_v := cam.v_offset
	var elapsed := 0.0
	while elapsed < duration:
		if not is_inside_tree() or not is_instance_valid(cam):
			return
		elapsed += get_process_delta_time()
		var strength := intensity * (1.0 - clampf(elapsed / duration, 0.0, 1.0))
		cam.h_offset = original_h + randf_range(-strength, strength)
		cam.v_offset = original_v + randf_range(-strength, strength)
		await get_tree().process_frame
	if is_instance_valid(cam):
		cam.h_offset = original_h
		cam.v_offset = original_v


func _tremble_beat(cam: Camera3D, duration: float, intensity: float) -> void:
	if cam == null:
		await get_tree().create_timer(duration).timeout
		return
	var original_h := cam.h_offset
	var original_v := cam.v_offset
	var elapsed := 0.0
	while elapsed < duration:
		if not is_inside_tree() or not is_instance_valid(cam):
			return
		elapsed += get_process_delta_time()
		cam.h_offset = original_h + randf_range(-intensity, intensity)
		cam.v_offset = original_v + randf_range(-intensity, intensity)
		await get_tree().process_frame
	if is_instance_valid(cam):
		cam.h_offset = original_h
		cam.v_offset = original_v


# ── Horror shader overlay & ending title/quote ───────────────────────────────

func _build_cutscene_overlay() -> void:
	_cutscene_canvas = CanvasLayer.new()
	_cutscene_canvas.name = "HallwayCutsceneOverlay"
	_cutscene_canvas.layer = 110
	add_child(_cutscene_canvas)

	_horror_rect = ColorRect.new()
	_horror_rect.name = "HorrorPostOverlay"
	_horror_rect.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_horror_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if ResourceLoader.exists(HORROR_SHADER_PATH):
		var shader_res := load(HORROR_SHADER_PATH) as Shader
		if shader_res:
			_horror_material = ShaderMaterial.new()
			_horror_material.shader = shader_res
			_horror_material.set_shader_parameter(&"darkness_opacity", 0.05)
			_horror_material.set_shader_parameter(&"vignette_intensity", 0.0)
			_horror_material.set_shader_parameter(&"vignette_radius", 0.56)
			_horror_material.set_shader_parameter(&"vignette_feather", 0.42)
			_horror_material.set_shader_parameter(&"radial_blur_strength", 0.0)
			_horror_material.set_shader_parameter(&"radial_blur_samples", 10)
			_horror_material.set_shader_parameter(&"center_sharpness", 0.22)
			_horror_material.set_shader_parameter(&"peripheral_blur_falloff", 1.25)
			_horror_material.set_shader_parameter(&"blur_fade_intensity", 0.0)
			_horror_material.set_shader_parameter(&"focal_point", Vector2(0.5, 0.5))
			_horror_material.set_shader_parameter(&"desaturation", 0.0)
			_horror_rect.material = _horror_material
	_cutscene_canvas.add_child(_horror_rect)

	_black_overlay = ColorRect.new()
	_black_overlay.name = "BlackoutRect"
	_black_overlay.color = Color(0.0, 0.0, 0.0, 0.0)
	_black_overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_black_overlay.mouse_filter = Control.MOUSE_FILTER_STOP
	_black_overlay.visible = false
	_cutscene_canvas.add_child(_black_overlay)


func _set_horror_param(param: StringName, value: float) -> void:
	if _horror_material:
		_horror_material.set_shader_parameter(param, value)


func _get_horror_param(param: StringName, fallback: float) -> float:
	if _horror_material == null:
		return fallback
	var v: Variant = _horror_material.get_shader_parameter(param)
	if v is float or v is int:
		return float(v)
	return fallback


func _tween_horror_shader(vig: float, blur: float, desat: float, duration: float) -> void:
	if _horror_material == null:
		return
	var tw := create_tween().set_parallel(true)
	tw.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	tw.tween_method(func(v: float) -> void: _set_horror_param(&"vignette_intensity", v), _get_horror_param(&"vignette_intensity", 0.0), vig, duration)
	tw.tween_method(func(v: float) -> void: _set_horror_param(&"radial_blur_strength", v), _get_horror_param(&"radial_blur_strength", 0.0), blur, duration)
	tw.tween_method(func(v: float) -> void: _set_horror_param(&"blur_fade_intensity", v), _get_horror_param(&"blur_fade_intensity", 0.0), 0.75 if blur > 0.01 else 0.0, duration)
	tw.tween_method(func(v: float) -> void: _set_horror_param(&"desaturation", v), _get_horror_param(&"desaturation", 0.0), desat, duration)


func _pulse_radial_blur(peak_strength: float, duration: float) -> void:
	if _horror_material == null:
		return
	var tw := create_tween()
	tw.tween_method(func(v: float) -> void:
		_set_horror_param(&"radial_blur_strength", v)
		_set_horror_param(&"blur_fade_intensity", 0.85 if v > 0.005 else 0.0),
		peak_strength, 0.0, duration
	).set_trans(Tween.TRANS_QUART).set_ease(Tween.EASE_OUT)


func _show_ending_text() -> void:
	var bulletin_font := load(BULLETIN_FONT_PATH) as Font

	# Straight fade directly to solid black (no white flash or white screen).
	if fade_rect:
		fade_rect.visible = false
	if _black_overlay == null:
		_build_cutscene_overlay()
	_black_overlay.color = Color(0.0, 0.0, 0.0, 0.0)
	_black_overlay.visible = true

	_fade_out_all_cutscene_audio(1.6)
	var black_tween := create_tween()
	black_tween.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	black_tween.tween_property(_black_overlay, "color", Color(0.0, 0.0, 0.0, 1.0), 1.4)
	await black_tween.finished

	await get_tree().create_timer(1.0).timeout

	# "THE END" in Bulletin font
	var end_label := Label.new()
	end_label.name = "TheEndLabel"
	end_label.text = "THE END"
	if bulletin_font:
		end_label.add_theme_font_override("font", bulletin_font)
	end_label.add_theme_font_size_override("font_size", 76)
	end_label.add_theme_color_override("font_color", Color(0.95, 0.94, 0.92, 1.0))
	end_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	end_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	end_label.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	end_label.modulate.a = 0.0
	_cutscene_canvas.add_child(end_label)

	var end_in := create_tween()
	end_in.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	end_in.tween_property(end_label, "modulate:a", 1.0, 1.4)
	await end_in.finished
	await get_tree().create_timer(2.6).timeout

	var end_out := create_tween()
	end_out.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN)
	end_out.tween_property(end_label, "modulate:a", 0.0, 1.4)
	await end_out.finished
	end_label.queue_free()

	await get_tree().create_timer(0.8).timeout

	# Quote in Bulletin font
	var quote_label := Label.new()
	quote_label.name = "EndingQuoteLabel"
	quote_label.text = "“Don't run from your fears. Face them, and grow beyond them.”"
	if bulletin_font:
		quote_label.add_theme_font_override("font", bulletin_font)
	quote_label.add_theme_font_size_override("font_size", 34)
	quote_label.add_theme_color_override("font_color", Color(0.92, 0.91, 0.89, 1.0))
	quote_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	quote_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	quote_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	quote_label.anchor_left = 0.12
	quote_label.anchor_top = 0.0
	quote_label.anchor_right = 0.88
	quote_label.anchor_bottom = 1.0
	quote_label.offset_left = 0.0
	quote_label.offset_top = 0.0
	quote_label.offset_right = 0.0
	quote_label.offset_bottom = 0.0
	quote_label.modulate.a = 0.0
	_cutscene_canvas.add_child(quote_label)

	var quote_in := create_tween()
	quote_in.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	quote_in.tween_property(quote_label, "modulate:a", 1.0, 1.8)
	await quote_in.finished
	await get_tree().create_timer(4.2).timeout

	var quote_out := create_tween()
	quote_out.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN)
	quote_out.tween_property(quote_label, "modulate:a", 0.0, 1.8)
	await quote_out.finished

	if music_box_sfx:
		var music_fade := create_tween()
		music_fade.tween_property(music_box_sfx, "volume_db", -45.0, 1.6)
		music_fade.tween_callback(music_box_sfx.stop)
	if _night_player and is_instance_valid(_night_player):
		var night_fade := create_tween()
		night_fade.tween_property(_night_player, "volume_db", -45.0, 1.6)
		night_fade.tween_callback(_night_player.stop)

	await get_tree().create_timer(1.5).timeout


# ── Spatial & geometry helpers ───────────────────────────────────────────────

func _hallway_floor_point() -> Vector3:
	var hallway_shell := get_parent().get_node_or_null("hallway_shell") as Node3D
	if hallway_shell:
		return hallway_shell.to_global(Vector3(16.594, 1.05, -11.791))
	return enemy_run_end.global_position if enemy_run_end else Vector3.ZERO


func _sample_floor_y(at_pos: Vector3, fallback_y: float) -> float:
	if not is_inside_tree() or not get_viewport():
		return fallback_y
	var world := get_viewport().find_world_3d()
	if world == null:
		return fallback_y
	var exclude: Array[RID] = []
	if enemy is CollisionObject3D:
		exclude.append((enemy as CollisionObject3D).get_rid())
	for p in get_tree().get_nodes_in_group(&"player"):
		if p is CollisionObject3D:
			exclude.append((p as CollisionObject3D).get_rid())
	var query := PhysicsRayQueryParameters3D.create(
		at_pos + Vector3(0.0, 1.2, 0.0),
		at_pos + Vector3(0.0, -3.5, 0.0),
		0xFFFFFFFF,
		exclude
	)
	var hit := world.direct_space_state.intersect_ray(query)
	if not hit.is_empty():
		return float((hit["position"] as Vector3).y)
	return fallback_y


func _ensure_safe_enemy_stop_distance(player_node: Node3D, stop_pos: Vector3, min_dist: float) -> Vector3:
	if player_node == null:
		return stop_pos
	var flat_delta := stop_pos - player_node.global_position
	flat_delta.y = 0.0
	var dist := flat_delta.length()
	if dist >= min_dist or dist < 0.001:
		return stop_pos
	var pushed := player_node.global_position + flat_delta.normalized() * min_dist
	pushed.y = stop_pos.y
	return pushed


func _look_at_flat(node: Node3D, target: Vector3) -> void:
	var flat_target := Vector3(target.x, node.global_position.y, target.z)
	if node.global_position.distance_squared_to(flat_target) > 0.0001:
		node.look_at(flat_target, Vector3.UP)


func _unlock_final_door() -> void:
	var door_node: Node = final_door
	if door_node == null and final_door_name != "" and get_tree().current_scene:
		door_node = get_tree().current_scene.find_child(final_door_name, true, false)
	if not door_node:
		return
	if door_node.has_method(&"unlock_door"):
		door_node.call(&"unlock_door")
	elif door_node.has_method(&"open_door"):
		door_node.call(&"open_door")
	elif "locked" in door_node:
		door_node.set(&"locked", false)


# ── Audio helpers ────────────────────────────────────────────────────────────

func _stop_music_and_heartbeat() -> void:
	for node in get_tree().get_nodes_in_group(&"cutscene_mute"):
		if node is AudioStreamPlayer:
			(node as AudioStreamPlayer).stop()
		elif node is AudioStreamPlayer3D:
			(node as AudioStreamPlayer3D).stop()
	for node_name: String in ["Music", "BackgroundMusic", "Heartbeat", "HeartbeatPlayer", "HeartbeatSFX", "HeartbeatSound", "BasementAmbiance", "RainAudio"]:
		var audio_node := get_tree().current_scene.find_child(node_name, true, false) if get_tree().current_scene else null
		if audio_node and audio_node.has_method(&"stop"):
			audio_node.call(&"stop")


func _play_sfx(path: String, volume_db: float, pitch_scale: float = 1.0) -> AudioStreamPlayer:
	if not ResourceLoader.exists(path):
		return null
	var stream := load(path) as AudioStream
	if stream == null:
		return null
	var player := AudioStreamPlayer.new()
	player.stream = stream
	player.volume_db = volume_db
	player.pitch_scale = pitch_scale
	add_child(player)
	player.play()
	_sfx_players.append(player)
	return player


func _play_one_shot_sfx(path: String, volume_db: float, pitch_scale: float = 1.0) -> void:
	var p := _play_sfx(path, volume_db, pitch_scale)
	if p:
		p.finished.connect(func() -> void:
			_sfx_players.erase(p)
			if is_instance_valid(p):
				p.queue_free()
		)


func _start_looping_sfx(path: String, volume_db: float, pitch_scale: float = 1.0) -> AudioStreamPlayer:
	var p := _play_sfx(path, volume_db, pitch_scale)
	if p == null:
		return null
	p.set_meta(&"keep_looping", true)
	p.finished.connect(func() -> void:
		if is_instance_valid(p) and bool(p.get_meta(&"keep_looping", false)):
			p.play()
	)
	return p


func _stop_loop_player(p: AudioStreamPlayer) -> void:
	if p and is_instance_valid(p):
		p.set_meta(&"keep_looping", false)
		p.stop()


func _fade_out_all_cutscene_audio(duration: float) -> void:
	for p in _sfx_players:
		if not is_instance_valid(p):
			continue
		if p == _night_player:
			continue
		p.set_meta(&"keep_looping", false)
		if p.playing:
			var tw := create_tween()
			tw.tween_property(p, "volume_db", -45.0, duration)
			tw.tween_callback(p.stop)


func _start_audio(audio: Node, start_db: float) -> void:
	if audio == null:
		return
	if "volume_db" in audio:
		audio.volume_db = start_db
	if audio.has_method(&"play"):
		audio.call(&"play")


func _stop_audio(audio: Node) -> void:
	if audio and audio.has_method(&"stop"):
		audio.call(&"stop")
