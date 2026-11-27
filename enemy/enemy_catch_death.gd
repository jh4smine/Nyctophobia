extends Node

## Dedicated death-sequence controller for the enemy catch event.
##
## Attach as a child of the Enemy CharacterBody3D (sibling of ChaseBrain).
## Monitors distance to the player ONLY while the brain is in CHASE state.
## When the player is within `catch_distance` metres the sequence fires exactly
## once and can never re-trigger.
##
## Sequence order (guaranteed, tween-driven):
##   1. Catch & Freeze: player input/movement stopped; enemy AI/movement frozen;
##      curated catch audio (sub-drop, heartbeat, scuttle, heavy breath) + vignette.
##   2. Predatory Approach: camera whips smoothly to face Matthias while his upper
##      body and head lead the lunge with subtle irregular neck/head twitches.
##   3. Close-up Tension Pause: Matthias transitions to Idle close to the lens,
##      looming subtly with an involuntary neck twitch and heavy close breathing.
##   4. Bite / Lunge: brief anticipation coil -> sharp forward lunge(s) with
##      slight overshoot, controlled recoil, readable camera kick/FOV crunch, and
##      synchronized shriek + bone/jaw contact thuds.
##   5. Flash & Blackout: shock flash immediately on final impact drops decisively
##      to complete black, holding 1.0s of pure darkness.
##   6. Death Screen: "You are dead" (Bulletin V1 font) fades in white, bleeds to
##      bloody red, and reveals the Continue option indefinitely.

# ---------------------------------------------------------------------------
# Configuration
# ---------------------------------------------------------------------------

@export_group("Catch Trigger")
## Distance (metres) at which the catch fires while in CHASE state.
@export_range(0.5, 4.0, 0.1) var catch_distance: float = 1.35

@export_group("Approach")
## How long the player camera whips to face Matthias (seconds).
@export_range(0.1, 1.0, 0.05) var camera_snap_duration: float = 0.24
## Target camera FOV during close-up (tightens wide gameplay FOV cleanly onto face).
@export_range(40.0, 110.0, 1.0) var closeup_fov: float = 72.0
## How long Matthias takes to close into the tense close-up pose (seconds).
@export_range(0.1, 1.5, 0.05) var face_approach_duration: float = 0.36
## Eye-level distance from the camera where Matthias halts before biting (metres).
@export_range(0.3, 1.5, 0.05) var face_approach_distance: float = 0.56
## Hard minimum clearance from camera origin so mesh never clips the near plane.
@export_range(0.15, 0.6, 0.01) var face_min_camera_clearance: float = 0.25
## Fallback height of enemy face above root origin if Skeleton3D bone lookup fails.
@export_range(0.5, 2.2, 0.05) var fallback_head_height: float = 1.42
## Forward hunch angle during approach so head and upper torso lead the movement (degrees).
@export_range(0.0, 20.0, 0.5) var approach_lead_pitch_degrees: float = 8.0

@export_group("Tension Pause")
## Deliberate eerie pause looking at Matthias's face before the bite attack (seconds).
@export_range(0.05, 1.5, 0.05) var face_stare_duration: float = 0.45
## Subtle camera roll tilt during close-up pause (degrees).
@export_range(0.0, 15.0, 0.5) var stare_roll_degrees: float = 4.5
## Subtle forward creep distance during tension pause (metres).
@export_range(0.0, 0.15, 0.01) var stare_creep_distance: float = 0.05
## Magnitude of the involuntary neck/head twitch during tension pause (degrees).
@export_range(0.0, 15.0, 0.5) var stare_twitch_degrees: float = 5.0

@export_group("Bite & Lunge")
## Number of predatory bites before blackout.
@export_range(1, 5, 1) var bite_count: int = 3
## Total active strike+recoil time across all bites (seconds).
@export_range(0.3, 2.5, 0.05) var bite_total_duration: float = 1.05
## Brief anticipation draw-back before the attack launches (seconds).
@export_range(0.0, 0.3, 0.01) var bite_anticipation_duration: float = 0.08
## Forward lunge distance per bite toward the camera (metres).
@export_range(0.05, 0.45, 0.01) var bite_lunge_distance: float = 0.22
## Slight forward overshoot at strike peak before jaw-clamp settle (metres).
@export_range(0.0, 0.08, 0.005) var bite_overshoot_distance: float = 0.03
## Brief jaw-clamp hold at peak contact before recoil/blackout (seconds).
@export_range(0.0, 0.2, 0.01) var bite_jaw_hold: float = 0.06
## FOV during intermediate bite impacts — keeps the face legible (degrees).
@export_range(35.0, 72.0, 1.0) var bite_fov_crush: float = 56.0
## Tighter FOV on the final lethal bite impact (degrees).
@export_range(35.0, 72.0, 1.0) var final_bite_fov_crush: float = 50.0
## Readable camera impact offset during bites (metres).
@export_range(0.005, 0.12, 0.005) var camera_shake_offset: float = 0.032
## Readable camera roll kick during bites (degrees).
@export_range(0.0, 15.0, 0.5) var camera_shake_roll_degrees: float = 4.5

@export_group("Blackout & Death Screen")
## Duration of blackout fade following the impact flash (seconds).
@export_range(0.05, 2.0, 0.05) var blackout_duration: float = 0.26
## Pure black hold duration before "You are dead" appears (seconds).
@export_range(0.0, 3.0, 0.1) var death_text_delay: float = 1.0
## Duration for "You are dead" to transition from white to bloody red (seconds).
@export_range(0.2, 4.0, 0.1) var death_text_blood_fade_duration: float = 1.4
## Font size for the "You are dead" heading.
@export_range(24, 200, 2) var death_label_font_size: int = 76
# ---------------------------------------------------------------------------
# Assets & Constants (all verified in res://)
# ---------------------------------------------------------------------------

const SCREAM_SOUND_PATH:       String = "res://assets/sounds/enemy/scream.ogg"
const LAUGH_SOUND_PATH:        String = "res://assets/sounds/enemy/enemy_laugh.ogg"
const CRAWLER_MOVE_SOUND_PATH: String = "res://assets/sounds/enemy/chase/Fiddlesticks_FloraFatalis_MoveLong_1.ogg"
const BASS_DROP_SOUND_PATH:    String = "res://assets/sounds/bass_drop.mp3"
const HEARTBEAT_SOUND_PATH:    String = "res://assets/sounds/intense_heartbeat.mp3"
const PANTING_SOUND_PATH:      String = "res://assets/sounds/Panting.mp3"
const CONTACT_THUD_SOUND_PATH: String = "res://assets/sounds/door thud.mp3"
const UI_CLICK_SOUND_PATH:     String = "res://assets/sounds/click_button.mp3"

const HORROR_SHADER_PATH:      String = "res://player/first_chase_sprint_tutorial.gdshader"
const DEATH_FONT_PATH:         String = "res://assets/UI/font/bulletinV1.ttf"
const MENU_FONT_PATH:          String = "res://assets/UI/font/Inter-Variable.ttf"
const HEAD_BONE_CANDIDATES:    Array[String] = ["Bone.014_05", "Bone.013_04", "Head", "head"]

# Death menu styling matching Nyctophobia's minimal horror UI (main_menu.gd)
const MENU_INACTIVE_COLOR: Color = Color(0.573, 0.588, 0.608, 1.0) # #92969B
const MENU_ACTIVE_COLOR:   Color = Color(0.835, 0.824, 0.792, 1.0) # #D5D2CA
const MENU_RULE_COLOR:     Color = Color(0.420, 0.140, 0.120, 0.85)
const MENU_ACCENT_COLOR:   Color = Color(0.680, 0.110, 0.110, 1.0)
const DEATH_RED_COLOR:     Color = Color(0.680, 0.030, 0.030, 1.0)

# ---------------------------------------------------------------------------
# Internal State
# ---------------------------------------------------------------------------

var _triggered:        bool = false
var _sequence_running: bool = false
var _menu_ready:       bool = false
var _action_taken:     bool = false

@onready var _enemy:       CharacterBody3D = get_parent() as CharacterBody3D
@onready var _chase_brain: Node            = _enemy.get_node_or_null("ChaseBrain") if _enemy else null

# Cached scene nodes
var _player:              CharacterBody3D
var _player_head:         Node3D
var _player_camera_pivot: Node3D
var _player_camera:       Camera3D
var _animated_visual:     Node3D
var _visual_animator:     Node
var _visual_local_basis:  Basis = Basis.IDENTITY
var _head_height_offset:  float = 1.42
var _face_light:          OmniLight3D
var _sfx_players:         Array[AudioStreamPlayer] = []
var _hover_audio:         AudioStreamPlayer

# HUD nodes
var _death_canvas:      CanvasLayer
var _horror_rect:       ColorRect
var _horror_material:   ShaderMaterial
var _blood_flash_rect:  ColorRect
var _blackout_rect:     ColorRect
var _menu_root:         Control
var _death_label:       Label
var _divider_rule:      ColorRect
var _actions_box:       VBoxContainer
var _menu_buttons:      Array[Button] = []
var _menu_indicators:   Array[ColorRect] = []
var _selected_index:    int = -1
var _hovered_button:    Button
var _selection_tween:   Tween

var _active_tweens: Array[Tween] = []


# ---------------------------------------------------------------------------
# Lifecycle & Trigger Check (CHASE-only, one-shot)
# ---------------------------------------------------------------------------

func _ready() -> void:
	set_process_input(false)
	if _enemy == null:
		push_error("[EnemyCatchDeath] Must be a child of a CharacterBody3D.")
		set_physics_process(false)
		return
	if _chase_brain == null:
		push_error("[EnemyCatchDeath] ChaseBrain sibling not found.")
		set_physics_process(false)
		return


func _physics_process(_delta: float) -> void:
	if _triggered:
		return

	# Only fire when actively chasing.
	if not _chase_brain.has_method(&"get_state_name"):
		return
	if str(_chase_brain.call(&"get_state_name")) != "CHASE":
		return

	var player_node: CharacterBody3D = _find_player()
	if player_node == null:
		return

	# Use horizontal XZ distance (or 3D if smaller) so origin height offsets never block catch.
	var enemy_pos_2d  := Vector2(_enemy.global_position.x, _enemy.global_position.z)
	var player_pos_2d := Vector2(player_node.global_position.x, player_node.global_position.z)
	var dist_2d: float = enemy_pos_2d.distance_to(player_pos_2d)
	var dist_3d: float = _enemy.global_position.distance_to(player_node.global_position)
	if minf(dist_2d, dist_3d) > catch_distance:
		return

	_triggered = true
	set_physics_process(false)
	_begin_sequence(player_node)


func _input(event: InputEvent) -> void:
	if not _menu_ready or _action_taken or _menu_buttons.is_empty():
		return
	if event.is_action_pressed(&"ui_up") or event.is_action_pressed(&"up"):
		_set_selected_menu_index(0 if _selected_index <= 0 else _selected_index - 1, true)
		get_viewport().set_input_as_handled()
	elif event.is_action_pressed(&"ui_down") or event.is_action_pressed(&"down"):
		var next_idx: int = 0 if _selected_index < 0 else mini(_menu_buttons.size() - 1, _selected_index + 1)
		_set_selected_menu_index(next_idx, true)
		get_viewport().set_input_as_handled()
	elif event.is_action_pressed(&"ui_accept"):
		var idx: int = _selected_index if _selected_index >= 0 else 0
		_activate_menu_button(idx)
		get_viewport().set_input_as_handled()


# ---------------------------------------------------------------------------
# Sequence Entry
# ---------------------------------------------------------------------------

func _begin_sequence(player: CharacterBody3D) -> void:
	if _sequence_running:
		return
	_sequence_running = true
	_player = player

	print("[EnemyCatchDeath] Catch triggered – starting death sequence.")

	_cancel_player_tutorial()
	_freeze_player()
	_freeze_enemy_ai()

	_player_head         = _player.get_node_or_null("Head") as Node3D
	_player_camera_pivot = _player.get_node_or_null("Head/CameraEffectsPivot") as Node3D
	_player_camera       = _find_player_camera()
	_animated_visual     = _enemy.get_node_or_null("AnimatedVisual") as Node3D

	if is_instance_valid(_animated_visual):
		_visual_local_basis = _animated_visual.transform.basis
		_head_height_offset = _measure_head_height()

	_build_death_hud()
	_spawn_face_light()
	_set_enemy_pose(&"Running", 1.15, 0.08)
	_play_catch_audio()
	_pulse_shock_vignette()

	_run_camera_whip_and_approach()


# ---------------------------------------------------------------------------
# Step 1 – Freeze Player & Enemy Systems
# ---------------------------------------------------------------------------

func _freeze_player() -> void:
	if not is_instance_valid(_player):
		return
	if _player.has_method(&"freeze_for_death"):
		_player.call(&"freeze_for_death")
	else:
		_player.velocity = Vector3.ZERO
		_player.set_physics_process(false)
		_player.set_process_unhandled_input(false)
		_player.set_process_input(false)


func _freeze_enemy_ai() -> void:
	if is_instance_valid(_chase_brain):
		_chase_brain.set_physics_process(false)

	if _enemy.has_method(&"stop_moving"):
		_enemy.call(&"stop_moving")

	_enemy.set_physics_process(false)
	_enemy.velocity = Vector3.ZERO

	_visual_animator = _enemy.get_node_or_null("VisualAnimator")
	if _visual_animator != null:
		_visual_animator.set_process(false)

	var chase_audio: Node = _enemy.get_node_or_null("ChaseAudio")
	if chase_audio != null:
		if chase_audio.has_method(&"freeze"):
			chase_audio.call(&"freeze")
		else:
			chase_audio.set_process(false)
			if chase_audio is AudioStreamPlayer3D and (chase_audio as AudioStreamPlayer3D).playing:
				(chase_audio as AudioStreamPlayer3D).stop()

	for sibling_name: String in ["Perception", "FlashlightVulnerability"]:
		var sibling: Node = _enemy.get_node_or_null(sibling_name)
		if sibling != null:
			sibling.set_physics_process(false)
			sibling.set_process(false)


# ---------------------------------------------------------------------------
# Step 2 – Camera Whip & Predatory Upper-Body Approach
# ---------------------------------------------------------------------------

func _run_camera_whip_and_approach() -> void:
	if not is_instance_valid(_animated_visual) or not is_instance_valid(_player_camera):
		_run_devour_bites()
		return

	var to_enemy: Vector3 = _enemy.global_position - _player.global_position
	to_enemy.y = 0.0
	if to_enemy.length_squared() < 0.0001:
		to_enemy = -_player.global_transform.basis.z
		to_enemy.y = 0.0
	var look_dir: Vector3 = to_enemy.normalized()

	var target_yaw:   float = atan2(-look_dir.x, -look_dir.z)
	var current_yaw:  float = _player.rotation.y
	var shortest_yaw: float = current_yaw + wrapf(target_yaw - current_yaw, -PI, PI)

	# --- Smooth camera turn + subtle grab impact ---
	var cam_tween: Tween = create_tween()
	cam_tween.set_parallel(true)
	cam_tween.set_trans(Tween.TRANS_QUART)
	cam_tween.set_ease(Tween.EASE_OUT)

	cam_tween.tween_property(_player, "rotation:y", shortest_yaw, camera_snap_duration)

	if is_instance_valid(_player_head):
		var cur_head_y: float      = _player_head.rotation.y
		var shortest_head_y: float = cur_head_y + wrapf(0.0 - cur_head_y, -PI, PI)
		cam_tween.tween_property(_player_head, "rotation:x", deg_to_rad(1.5), camera_snap_duration)
		cam_tween.tween_property(_player_head, "rotation:y", shortest_head_y, camera_snap_duration)

	if is_instance_valid(_player_camera_pivot):
		cam_tween.tween_property(_player_camera_pivot, "rotation", Vector3.ZERO, camera_snap_duration)

	cam_tween.tween_property(
		_player_camera, "rotation:z", deg_to_rad(-stare_roll_degrees * 0.85), camera_snap_duration
	)
	cam_tween.tween_property(
		_player_camera,
		"fov",
		minf(_player_camera.fov, closeup_fov),
		camera_snap_duration
	)
	_track_tween(cam_tween)

	# Readable physical grab recoil on camera, settling before the tension pause.
	var cam_base_pos: Vector3 = _player_camera.position
	var grab_jolt_tween: Tween = create_tween()
	grab_jolt_tween.tween_property(
		_player_camera,
		"position",
		cam_base_pos + Vector3(0.0, -0.028, 0.036),
		camera_snap_duration * 0.36
	).set_trans(Tween.TRANS_EXPO).set_ease(Tween.EASE_OUT)
	grab_jolt_tween.tween_property(
		_player_camera,
		"position",
		cam_base_pos,
		camera_snap_duration * 0.64
	).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	_track_tween(grab_jolt_tween)

	# Promote AnimatedVisual to world space smoothly without snapping.
	var start_visual_global: Transform3D = _animated_visual.global_transform
	_animated_visual.top_level = true
	_animated_visual.global_transform = start_visual_global

	# Compute exact post-whip camera eye world position.
	var local_cam_offset: Vector3 = cam_base_pos
	if is_instance_valid(_player_camera_pivot):
		local_cam_offset = _player_camera_pivot.position + local_cam_offset
	if is_instance_valid(_player_head):
		local_cam_offset = _player_head.position + local_cam_offset
	var snapped_player_basis: Basis = Basis(Vector3.UP, shortest_yaw)
	var cam_eye_world: Vector3 = _player.global_position + snapped_player_basis * local_cam_offset

	var safe_dist: float           = maxf(face_approach_distance, face_min_camera_clearance)
	var target_head_world: Vector3 = cam_eye_world + look_dir * safe_dist
	var closeup_head_world: Vector3 = Vector3(
		target_head_world.x,
		cam_eye_world.y + 0.03,
		target_head_world.z
	)
	var target_root_pos: Vector3 = Vector3(
		closeup_head_world.x,
		closeup_head_world.y - _head_height_offset,
		closeup_head_world.z
	)

	# Face AnimatedVisual directly toward the camera (compensating the mesh's 180-deg flip).
	var enemy_facing_basis: Basis  = Basis.looking_at(-look_dir, Vector3.UP)
	var target_visual_basis: Basis = enemy_facing_basis * _visual_local_basis

	var start_pos: Vector3   = start_visual_global.origin
	var start_basis: Basis   = start_visual_global.basis.orthonormalized()
	var end_basis: Basis     = target_visual_basis.orthonormalized()
	var start_scale: Vector3 = start_visual_global.basis.get_scale()
	var end_scale: Vector3   = target_visual_basis.get_scale()
	var cam_right: Vector3   = snapped_player_basis.x.normalized()
	var up_head_vec: Vector3 = Vector3(0.0, _head_height_offset, 0.0)

	# Predatory approach:
	# - Head & upper body lean forward (`approach_lead_pitch_degrees`), rising to eye-lock near arrival.
	# - Subtle irregular neck/head twitches & body instability avoid robotic gliding.
	var approach_tween: Tween = create_tween()
	approach_tween.set_trans(Tween.TRANS_CUBIC)
	approach_tween.set_ease(Tween.EASE_OUT)
	approach_tween.tween_method(
		func(progress: float) -> void:
			if not is_instance_valid(_animated_visual):
				return
			var twitch: float       = _evaluate_irregular_twitch(progress)
			var lead_pitch: float   = sin(progress * PI) * deg_to_rad(approach_lead_pitch_degrees) + progress * deg_to_rad(1.5)
			var roll_sway: float    = sin(progress * 7.8) * deg_to_rad(2.2) * (1.0 - progress * 0.7) + twitch * deg_to_rad(3.6)
			var yaw_jitter: float   = twitch * deg_to_rad(2.8)
			var delta_rot: Basis = (
				Basis(Vector3.UP, yaw_jitter)
				* Basis(look_dir, roll_sway)
				* Basis(cam_right, lead_pitch)
			)
			# Subtle uneven stride thud & lateral body instability that settles smoothly to 0 at arrival.
			var instability := Vector3(
				sin(progress * 10.5) * 0.024 * (1.0 - progress),
				absf(sin(progress * PI * 2.0)) * 0.036 * (1.0 - progress),
				0.0
			)
			var interp_rot: Basis   = start_basis.slerp(end_basis, progress)
			var final_basis: Basis  = delta_rot * interp_rot.scaled(start_scale.lerp(end_scale, progress))
			# Anchor foot position at start (0.0) and exact face center on arrival (1.0).
			var pivot_comp: Vector3 = progress * (delta_rot * up_head_vec - up_head_vec)
			var final_pos: Vector3  = start_pos.lerp(target_root_pos, progress) - pivot_comp + cam_right * instability.x + Vector3(0.0, instability.y, 0.0)
			_animated_visual.global_transform = Transform3D(final_basis, final_pos),
		0.0,
		1.0,
		face_approach_duration
	)
	_track_tween(approach_tween)

	await approach_tween.finished
	if cam_tween.is_running():
		await cam_tween.finished
	if grab_jolt_tween.is_running():
		await grab_jolt_tween.finished

	if not _sequence_running:
		return

	# Compute exact head/basis after approach (with the settled +1.5 deg brow angle).
	var settled_basis: Basis = Basis(cam_right, deg_to_rad(1.5)) * target_visual_basis

	if face_stare_duration > 0.0:
		await _run_tension_pause(face_stare_duration, look_dir, cam_right, closeup_head_world, settled_basis)
		if not _sequence_running:
			return

	_run_devour_bites(closeup_head_world, target_visual_basis, look_dir)


# ---------------------------------------------------------------------------
# Step 3 – Close-Up Tension Pause (Idle silhouette + irregular neck twitch)
# ---------------------------------------------------------------------------

func _run_tension_pause(
	duration: float,
	look_dir: Vector3,
	cam_right: Vector3,
	head_world: Vector3,
	base_basis: Basis
) -> void:
	if not is_instance_valid(_player_camera):
		return

	# Cross-fade limbs from sprinting into slow eerie Idle breathing pose.
	_set_enemy_pose(&"Idle", 0.65, 0.18)

	var cam_base_pos: Vector3 = _player_camera.position
	var up_head_vec := Vector3(0.0, _head_height_offset, 0.0)

	# Slow camera roll, creeping vignette shadow, pale rim boost, and subtle lean-in.
	var pause_tween: Tween = create_tween()
	pause_tween.set_parallel(true)
	pause_tween.tween_property(
		_player_camera, "rotation:z", deg_to_rad(-stare_roll_degrees), duration * 0.7
	).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)

	if _horror_material != null:
		var start_vig: float = _get_shader_float(&"vignette_intensity", 0.45)
		pause_tween.tween_method(
			func(v: float) -> void: _set_horror_param(&"vignette_intensity", v),
			start_vig, 0.64, duration * 0.75
		)

	if is_instance_valid(_face_light):
		pause_tween.tween_property(_face_light, "light_energy", 1.72, duration * 0.55)

	# Gentle low-amplitude camera tremble — tense without obscuring silhouette.
	var step_count: int   = maxi(3, int(round(duration / 0.075)))
	var step_time:  float = duration / float(step_count)
	var tremble_tween: Tween = create_tween()
	for i: int in range(step_count):
		var jitter := Vector3(
			randf_range(-0.007, 0.007),
			randf_range(-0.006, 0.006),
			0.0
		)
		tremble_tween.tween_property(_player_camera, "position", cam_base_pos + jitter, step_time)
	tremble_tween.tween_property(_player_camera, "position", cam_base_pos, 0.03)
	_track_tween(pause_tween)
	_track_tween(tremble_tween)

	# Drive slow forward creep + one sharp involuntary neck/head twitch mid-pause.
	if is_instance_valid(_animated_visual):
		var twitch_sfx_played: bool = false
		var mesh_tween: Tween = create_tween()
		mesh_tween.tween_method(
			func(t: float) -> void:
				if not is_instance_valid(_animated_visual):
					return
				# Smooth slow forward creep toward lens.
				var creep: float = ease(t, -1.6) * stare_creep_distance
				var pose_head: Vector3 = head_world - look_dir * creep
				# Sharp asymmetric head twitch firing around t = 0.38 -> settles by t = 0.72.
				var twitch_env: float = _pulse_envelope(t, 0.36, 0.07, 0.22)
				if twitch_env > 0.45 and not twitch_sfx_played:
					twitch_sfx_played = true
					_play_sfx(CONTACT_THUD_SOUND_PATH, -15.5, 1.48)
				var head_roll: float  = deg_to_rad(-3.0 * t + stare_twitch_degrees * twitch_env)
				var head_yaw: float   = deg_to_rad(-3.2 * twitch_env)
				var head_pitch: float = deg_to_rad(-1.5 * twitch_env)
				var delta_rot: Basis = (
					Basis(Vector3.UP, head_yaw)
					* Basis(look_dir, head_roll)
					* Basis(cam_right, head_pitch)
				)
				var root_pos: Vector3 = pose_head - delta_rot * up_head_vec
				_animated_visual.global_transform = Transform3D(delta_rot * base_basis, root_pos),
			0.0,
			1.0,
			duration
		)
		_track_tween(mesh_tween)
		await mesh_tween.finished

	if tremble_tween.is_running():
		await tremble_tween.finished


# ---------------------------------------------------------------------------
# Step 4 – Bite / Lunge (Anticipation -> Sharp Strike -> Overshoot -> Recoil)
# ---------------------------------------------------------------------------

func _run_devour_bites(
	closeup_head_world: Vector3 = Vector3.ZERO,
	un_tilted_basis: Basis = Basis.IDENTITY,
	look_dir: Vector3 = Vector3.ZERO
) -> void:
	var count:        int   = maxi(1, bite_count)
	var per_bite_dur: float = bite_total_duration / float(count)

	var cam_pos:          Vector3 = _player_camera.global_position if is_instance_valid(_player_camera) else Vector3.ZERO
	var cam_start_pos:    Vector3 = _player_camera.position if is_instance_valid(_player_camera) else Vector3.ZERO
	var cam_start_fov:    float   = _player_camera.fov if is_instance_valid(_player_camera) else closeup_fov
	var cam_forward:      Vector3 = -_player_camera.global_transform.basis.z if is_instance_valid(_player_camera) else Vector3.FORWARD
	var cam_forward_flat := Vector3(cam_forward.x, 0.0, cam_forward.z).normalized()
	if cam_forward_flat.length_squared() < 0.001:
		cam_forward_flat = look_dir if look_dir.length_squared() > 0.001 else Vector3.FORWARD
	var cam_right: Vector3 = _player_camera.global_transform.basis.x.normalized() if is_instance_valid(_player_camera) else Vector3.RIGHT

	var visual_origin:     Vector3 = _animated_visual.global_position if is_instance_valid(_animated_visual) else Vector3.ZERO
	var visual_base_basis: Basis   = _animated_visual.global_transform.basis if is_instance_valid(_animated_visual) else Basis.IDENTITY
	var rest_head_world:   Vector3 = (
		(closeup_head_world - cam_forward_flat * stare_creep_distance)
		if closeup_head_world != Vector3.ZERO
		else (visual_origin + Vector3.UP * _head_height_offset)
	)
	var clean_basis: Basis = un_tilted_basis if un_tilted_basis != Basis.IDENTITY else visual_base_basis
	var up_head_vec := Vector3(0.0, _head_height_offset, 0.0)

	# Cap lunge + overshoot against minimum clearance so mesh never clips the camera near plane.
	var current_clearance: float = Vector2(rest_head_world.x - cam_pos.x, rest_head_world.z - cam_pos.z).length()
	var max_safe_lunge:    float = maxf(0.05, current_clearance - face_min_camera_clearance)

	# --- Anticipation coil before first lunge ---
	_set_enemy_pose(&"Running", 1.65, 0.04)
	if bite_anticipation_duration > 0.0 and is_instance_valid(_animated_visual):
		var coil_rot   := Basis(cam_right, deg_to_rad(-4.5))
		var coil_head  := rest_head_world + cam_forward_flat * 0.045 + Vector3(0.0, 0.015, 0.0)
		var coil_root  := coil_head - coil_rot * up_head_vec
		var coil_tween := create_tween().set_parallel(true)
		coil_tween.tween_property(
			_animated_visual, "global_transform",
			Transform3D(coil_rot * clean_basis, coil_root),
			bite_anticipation_duration
		).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
		if is_instance_valid(_player_camera):
			coil_tween.tween_property(
				_player_camera, "fov", minf(90.0, cam_start_fov + 2.5), bite_anticipation_duration
			).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
		_track_tween(coil_tween)
		await coil_tween.finished
		if not _sequence_running:
			return

	for bite_idx: int in range(count):
		if not _sequence_running:
			return

		var is_final_bite:  bool  = (bite_idx == count - 1)
		var bite_t:         float = float(bite_idx) / float(maxi(1, count - 1))
		var lunge_fraction: float = 1.0 if is_final_bite else lerpf(0.68, 0.88, bite_t)
		var hold_dist:      float = minf(bite_lunge_distance * lunge_fraction, max_safe_lunge)
		var overshoot_dist: float = minf(hold_dist + bite_overshoot_distance, max_safe_lunge)
		var roll_sign:      float = -1.0 if (bite_idx % 2 == 0) else 1.0
		var strike_time:    float = per_bite_dur * 0.34
		var settle_time:    float = 0.04
		var recoil_time:    float = per_bite_dur * 0.62

		# Synchronized shriek on lunge launch + layered deranged laugh on final crunch.
		if bite_idx == 0:
			_play_sfx(SCREAM_SOUND_PATH, -2.0, 0.96)
		elif is_final_bite:
			_play_sfx(LAUGH_SOUND_PATH, -5.5, 0.82)

		var pitch_rad:     float = deg_to_rad(9.0 + float(bite_idx) * 2.5)
		var tear_roll_rad: float = deg_to_rad(roll_sign * (5.0 + float(bite_idx) * 1.5))
		var tear_yaw_rad:  float = deg_to_rad(roll_sign * 3.5)
		var delta_rot: Basis = (
			Basis(Vector3.UP, tear_yaw_rad)
			* Basis(cam_forward_flat, tear_roll_rad)
			* Basis(cam_right, pitch_rad)
		)
		var bite_basis: Basis = delta_rot * clean_basis
		var head_rot_offset: Vector3 = delta_rot * up_head_vec

		# --- STRIKE: sharp acceleration into slight overshoot ---
		var strike_tween: Tween = create_tween()
		strike_tween.set_parallel(true)

		if is_instance_valid(_animated_visual):
			var overshoot_head: Vector3 = rest_head_world - cam_forward_flat * overshoot_dist + Vector3(0.0, -0.035, 0.0)
			strike_tween.tween_property(
				_animated_visual, "global_transform",
				Transform3D(bite_basis, overshoot_head - head_rot_offset),
				strike_time
			).set_trans(Tween.TRANS_EXPO).set_ease(Tween.EASE_IN)

		if is_instance_valid(_player_camera):
			var shake_vec := Vector3(
				roll_sign * camera_shake_offset * 0.75,
				-camera_shake_offset,
				0.020
			)
			strike_tween.tween_property(
				_player_camera, "position", cam_start_pos + shake_vec, strike_time
			).set_trans(Tween.TRANS_EXPO).set_ease(Tween.EASE_IN)
			strike_tween.tween_property(
				_player_camera,
				"rotation:z",
				deg_to_rad(roll_sign * (camera_shake_roll_degrees + float(bite_idx) * 1.2)),
				strike_time
			).set_trans(Tween.TRANS_EXPO).set_ease(Tween.EASE_IN)
			var target_fov: float = final_bite_fov_crush if is_final_bite else bite_fov_crush
			strike_tween.tween_property(
				_player_camera, "fov", target_fov, strike_time
			).set_trans(Tween.TRANS_EXPO).set_ease(Tween.EASE_IN)

		if is_instance_valid(_face_light):
			strike_tween.tween_property(
				_face_light, "light_color", Color(1.0, 0.62, 0.62, 1.0), strike_time
			)
			strike_tween.tween_property(
				_face_light, "light_energy", 2.05 if is_final_bite else 1.85, strike_time
			)

		if is_instance_valid(_player_head):
			var pitch_kick: float = deg_to_rad(-14.0 if is_final_bite else -6.5 * roll_sign)
			strike_tween.tween_property(
				_player_head, "rotation:x", pitch_kick, strike_time
			).set_trans(Tween.TRANS_EXPO).set_ease(Tween.EASE_IN)

		if is_instance_valid(_blood_flash_rect):
			_blood_flash_rect.visible = true
			var flash_alpha: float = 0.68 if is_final_bite else 0.34 + float(bite_idx) * 0.08
			strike_tween.tween_property(
				_blood_flash_rect,
				"color",
				Color(0.50, 0.0, 0.0, flash_alpha),
				strike_time
			).set_trans(Tween.TRANS_EXPO).set_ease(Tween.EASE_IN)

		if _horror_material != null:
			var cur_desat:    float = _get_shader_float(&"desaturation", 0.0)
			var target_desat: float = minf(0.90, 0.25 + float(bite_idx) * 0.25)
			strike_tween.tween_method(
				func(v: float) -> void: _set_horror_param(&"desaturation", v),
				cur_desat, target_desat, strike_time
			)
			strike_tween.tween_method(
				func(v: float) -> void: _set_horror_param(&"radial_blur_strength", v),
				0.0, 0.26 if is_final_bite else 0.18, strike_time
			)
			strike_tween.tween_method(
				func(v: float) -> void: _set_horror_param(&"blur_fade_intensity", v),
				0.0, 0.85 if is_final_bite else 0.72, strike_time
			)

		_track_tween(strike_tween)
		await strike_tween.finished
		if not _sequence_running:
			return

		# Heavy contact thud right at bite impact (deepest on the final fatal bite).
		_play_sfx(
			CONTACT_THUD_SOUND_PATH,
			-1.0 if is_final_bite else -3.5,
			0.62 if is_final_bite else (0.80 - float(bite_idx) * 0.06)
		)

		# Final bite transitions IMMEDIATELY from impact to flash/blackout.
		if is_final_bite:
			break

		# --- Controlled overshoot settle -> jaw clamp hold ---
		if is_instance_valid(_animated_visual) and overshoot_dist > hold_dist:
			var hold_head: Vector3 = rest_head_world - cam_forward_flat * hold_dist + Vector3(0.0, -0.03, 0.0)
			var settle_tween: Tween = create_tween()
			settle_tween.tween_property(
				_animated_visual, "global_transform",
				Transform3D(bite_basis, hold_head - head_rot_offset),
				settle_time
			).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
			_track_tween(settle_tween)
			await settle_tween.finished
			if not _sequence_running:
				return

		if bite_jaw_hold > 0.0:
			await get_tree().create_timer(bite_jaw_hold).timeout
		if not _sequence_running:
			return

		# --- Controlled recoil before next bite ---
		var recoil_tween: Tween = create_tween()
		recoil_tween.set_parallel(true)

		if is_instance_valid(_animated_visual):
			var recoil_rot   := Basis(cam_right, deg_to_rad(-2.0))
			var recoil_head  := rest_head_world + cam_forward_flat * 0.02
			recoil_tween.tween_property(
				_animated_visual, "global_transform",
				Transform3D(recoil_rot * clean_basis, recoil_head - recoil_rot * up_head_vec),
				recoil_time
			).set_trans(Tween.TRANS_QUART).set_ease(Tween.EASE_OUT)

		if is_instance_valid(_player_camera):
			recoil_tween.tween_property(
				_player_camera, "position", cam_start_pos, recoil_time
			).set_trans(Tween.TRANS_QUART).set_ease(Tween.EASE_OUT)
			recoil_tween.tween_property(
				_player_camera, "rotation:z",
				deg_to_rad(-stare_roll_degrees * 0.7 * roll_sign),
				recoil_time
			).set_trans(Tween.TRANS_QUART).set_ease(Tween.EASE_OUT)
			recoil_tween.tween_property(
				_player_camera, "fov", cam_start_fov, recoil_time
			).set_trans(Tween.TRANS_QUART).set_ease(Tween.EASE_OUT)

		if is_instance_valid(_face_light):
			recoil_tween.tween_property(
				_face_light, "light_color", Color(0.84, 0.88, 0.96, 1.0), recoil_time
			)
			recoil_tween.tween_property(
				_face_light, "light_energy", 1.55, recoil_time
			)

		if is_instance_valid(_player_head):
			recoil_tween.tween_property(
				_player_head, "rotation:x", deg_to_rad(1.5), recoil_time
			).set_trans(Tween.TRANS_QUART).set_ease(Tween.EASE_OUT)

		if is_instance_valid(_blood_flash_rect):
			recoil_tween.tween_property(
				_blood_flash_rect,
				"color",
				Color(0.40, 0.0, 0.0, 0.16),
				recoil_time
			).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)

		if _horror_material != null:
			recoil_tween.tween_method(
				func(v: float) -> void: _set_horror_param(&"radial_blur_strength", v),
				0.18, 0.0, recoil_time
			)
			recoil_tween.tween_method(
				func(v: float) -> void: _set_horror_param(&"blur_fade_intensity", v),
				0.72, 0.0, recoil_time
			)

		_track_tween(recoil_tween)
		await recoil_tween.finished

	if not _sequence_running:
		return
	_run_blackout()


# ---------------------------------------------------------------------------
# Step 5 – Flash -> Blackout -> 1s Pure Black
# ---------------------------------------------------------------------------

func _run_blackout() -> void:
	if not is_instance_valid(_blackout_rect):
		_run_show_death_text()
		return

	# Sharp shock flash directly upon final bite impact, then decisive plunge into pure black.
	_blackout_rect.color   = Color(1.0, 0.94, 0.94, 0.0)
	_blackout_rect.visible = true

	var flash_tween: Tween = create_tween()
	flash_tween.tween_property(
		_blackout_rect, "color", Color(1.0, 0.92, 0.92, 0.92), 0.06
	).set_trans(Tween.TRANS_EXPO).set_ease(Tween.EASE_OUT)
	_track_tween(flash_tween)
	await flash_tween.finished
	if not _sequence_running:
		return

	# Fade smoothly yet decisively to complete black while tapering off death SFX.
	_fade_out_active_audio(blackout_duration + 0.35)

	var fade_tween: Tween = create_tween()
	fade_tween.set_parallel(true)
	fade_tween.set_trans(Tween.TRANS_QUART)
	fade_tween.set_ease(Tween.EASE_IN)
	fade_tween.tween_property(_blackout_rect, "color", Color(0.0, 0.0, 0.0, 1.0), blackout_duration)

	if is_instance_valid(_player_head):
		fade_tween.tween_property(
			_player_head, "rotation:x", deg_to_rad(-26.0), blackout_duration
		)
	if is_instance_valid(_player_camera):
		fade_tween.tween_property(
			_player_camera, "rotation:z", deg_to_rad(18.0), blackout_duration
		)

	if _horror_material != null:
		fade_tween.tween_method(
			func(v: float) -> void: _set_horror_param(&"desaturation", v),
			_get_shader_float(&"desaturation", 0.8), 1.0, blackout_duration
		)
		fade_tween.tween_method(
			func(v: float) -> void: _set_horror_param(&"vignette_intensity", v),
			_get_shader_float(&"vignette_intensity", 0.64), 0.0, blackout_duration
		)

	_track_tween(fade_tween)
	await fade_tween.finished

	if not _sequence_running:
		return
	_run_show_death_text()


# ---------------------------------------------------------------------------
# Step 6 – Show Death Text (White -> Bloody Red) & Continue Option
# ---------------------------------------------------------------------------

func _run_show_death_text() -> void:
	# Hold pure black screen for `death_text_delay` (1.0s default).
	if death_text_delay > 0.0:
		await get_tree().create_timer(death_text_delay).timeout
	if not _sequence_running or not is_instance_valid(_death_label):
		return

	# Display exactly "You are dead" in crisp white first.
	if _death_label.label_settings != null:
		_death_label.label_settings.font_color = Color(1.0, 1.0, 1.0, 1.0)
	_death_label.modulate.a = 0.0
	_death_label.visible    = true

	if is_instance_valid(_menu_root):
		_menu_root.visible = true

	var text_tween: Tween = create_tween()
	text_tween.tween_property(
		_death_label, "modulate:a", 1.0, 0.35
	).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	text_tween.tween_interval(0.35)
	if _death_label.label_settings != null:
		text_tween.tween_property(
			_death_label.label_settings,
			"font_color",
			DEATH_RED_COLOR,
			death_text_blood_fade_duration
		).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	_track_tween(text_tween)
	await text_tween.finished
	if not _sequence_running:
		return

	_reveal_death_menu()


func _reveal_death_menu() -> void:
	if not is_instance_valid(_actions_box) or not is_instance_valid(_divider_rule):
		return

	_divider_rule.modulate.a = 0.0
	_actions_box.modulate.a  = 0.0
	_divider_rule.visible    = true
	_actions_box.visible     = true

	var reveal_tween: Tween = create_tween().set_parallel(true)
	reveal_tween.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	reveal_tween.tween_property(_divider_rule, "modulate:a", 1.0, 0.45)
	reveal_tween.tween_property(_actions_box, "modulate:a", 1.0, 0.55)
	_track_tween(reveal_tween)
	await reveal_tween.finished
	if not _sequence_running:
		return

	for button: Button in _menu_buttons:
		button.disabled = false
	_menu_ready = true
	set_process_input(true)
	# Keep the death UI and its controller interactive while the world is paused.
	process_mode = Node.PROCESS_MODE_ALWAYS
	_death_canvas.process_mode = Node.PROCESS_MODE_ALWAYS
	get_tree().paused = true
	Input.set_mouse_mode(Input.MOUSE_MODE_VISIBLE)
	if is_instance_valid(_hovered_button):
		var hover_idx: int = _menu_buttons.find(_hovered_button)
		if hover_idx >= 0:
			_set_selected_menu_index(hover_idx, false)


# ---------------------------------------------------------------------------
# Continue Action & Menu Interaction
# ---------------------------------------------------------------------------

func _on_menu_button_hovered(button: Button, idx: int) -> void:
	_hovered_button = button
	if not _menu_ready or _action_taken:
		return
	_set_selected_menu_index(idx, true)


func _on_menu_button_unhovered(button: Button) -> void:
	if _hovered_button == button:
		_hovered_button = null
	if not _menu_ready or _action_taken:
		return
	if _hovered_button == null:
		_set_selected_menu_index(-1, false)


func _set_selected_menu_index(idx: int, play_sound: bool) -> void:
	if idx == _selected_index:
		return
	_selected_index = idx
	if play_sound and idx >= 0 and is_instance_valid(_hover_audio):
		_hover_audio.play()

	if _selection_tween != null and _selection_tween.is_running():
		_selection_tween.kill()
	_selection_tween = create_tween().set_parallel(true)
	_selection_tween.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)

	for i: int in range(_menu_buttons.size()):
		var is_active: bool     = (i == _selected_index)
		var target_col: Color   = MENU_ACTIVE_COLOR if is_active else MENU_INACTIVE_COLOR
		var target_alpha: float = 1.0 if is_active else 0.0
		_selection_tween.tween_property(_menu_buttons[i], "modulate", target_col, 0.15)
		if i < _menu_indicators.size() and is_instance_valid(_menu_indicators[i]):
			_selection_tween.tween_property(_menu_indicators[i], "modulate:a", target_alpha, 0.15)


func _activate_menu_button(idx: int) -> void:
	if idx == 0:
		_on_continue_pressed()


func _on_continue_pressed() -> void:
	if not _menu_ready or _action_taken:
		return
	_action_taken = true
	# Leave the button signal stack before starting the async cleanup/scene handoff.
	call_deferred(&"_finish_continue_transition")


func _finish_continue_transition() -> void:
	await _prepare_scene_exit()
	_transition_to_retry()


func _prepare_scene_exit() -> void:
	_action_taken = true
	_menu_ready   = false
	_sequence_running = false
	set_process_input(false)
	set_physics_process(false)
	for button: Button in _menu_buttons:
		button.disabled = true

	if is_instance_valid(_hover_audio):
		_hover_audio.play()

	# Clear any lingering task/caption banners carried in the autoload.
	var captions: Node = get_node_or_null("/root/Captions")
	if captions != null:
		if captions.has_method(&"clear_task"):
			captions.call(&"clear_task")
		if captions.has_method(&"clear_caption"):
			captions.call(&"clear_caption")

	# Fade the title and buttons cleanly into pure black before scene transition.
	if is_instance_valid(_menu_root):
		var out_tween: Tween = create_tween()
		out_tween.tween_property(_menu_root, "modulate:a", 0.0, 0.35).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN)
		_track_tween(out_tween)
		await out_tween.finished

	# Keep the opaque death screen over the paused world until the transition has
	# faded fully to black. The old level's _exit_tree cleanup removes this HUD.
	_sequence_running = false
	_kill_active_tweens()
	if _selection_tween != null and _selection_tween.is_running():
		_selection_tween.kill()
	for sfx: AudioStreamPlayer in _sfx_players:
		if is_instance_valid(sfx):
			sfx.stop()
	if is_instance_valid(_hover_audio):
		_hover_audio.stop()
	if is_instance_valid(_face_light):
		_face_light.visible = false
		_face_light.light_energy = 0.0
		_face_light.light_cull_mask = 0
		_face_light.queue_free()
	Engine.time_scale = 1.0
	Input.set_mouse_mode(Input.MOUSE_MODE_VISIBLE)


func _transition_to_retry() -> void:
	var scene_transition: Node = get_node_or_null("/root/SceneTransition")
	if scene_transition == null or not scene_transition.has_method(&"change_scene_with_fade"):
		get_tree().paused = false
		push_error("[EnemyCatchDeath] SceneTransition autoload is unavailable; cannot retry.")
		return

	# Reload the house at its opening player spawn in the living room. The cutscene
	# route can leave retry dependent on cutscene progression before gameplay resumes.
	# Avoid the renderer light-flush workaround during this scene replacement.
	scene_transition.call_deferred(
		&"change_scene_with_fade",
		"res://levels/main_house_2.tscn",
		false,
		false,
		true,
		Callable(self, "_on_retry_transition_failed")
	)


func _on_retry_transition_failed() -> void:
	get_tree().paused = false
	_action_taken = false
	_menu_ready = true
	set_process_input(true)
	for button: Button in _menu_buttons:
		if is_instance_valid(button):
			button.disabled = false
	if is_instance_valid(_menu_root):
		_menu_root.modulate.a = 1.0
	Input.set_mouse_mode(Input.MOUSE_MODE_VISIBLE)


# ---------------------------------------------------------------------------
# HUD, Lighting & Audio Setup
# ---------------------------------------------------------------------------

func _build_death_hud() -> void:
	_death_canvas      = CanvasLayer.new()
	_death_canvas.name  = "EnemyCatchDeathHUD"
	_death_canvas.layer = 130

	# --- Shader horror overlay (vignette / radial-blur / desaturation) ---
	_horror_rect                = ColorRect.new()
	_horror_rect.name           = "HorrorOverlay"
	_horror_rect.anchors_preset = Control.PRESET_FULL_RECT
	_horror_rect.anchor_right   = 1.0
	_horror_rect.anchor_bottom  = 1.0
	_horror_rect.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_horror_rect.grow_vertical  = Control.GROW_DIRECTION_BOTH
	_horror_rect.mouse_filter   = Control.MOUSE_FILTER_STOP

	var shader_res: Shader = load(HORROR_SHADER_PATH) if ResourceLoader.exists(HORROR_SHADER_PATH) else null
	if shader_res != null:
		_horror_material = ShaderMaterial.new()
		_horror_material.shader = shader_res
		_horror_material.set_shader_parameter("vignette_intensity",      0.26)
		_horror_material.set_shader_parameter("vignette_radius",         0.54)
		_horror_material.set_shader_parameter("vignette_feather",        0.40)
		_horror_material.set_shader_parameter("darkness_opacity",        0.06)
		_horror_material.set_shader_parameter("radial_blur_strength",    0.0)
		_horror_material.set_shader_parameter("blur_fade_intensity",     0.0)
		_horror_material.set_shader_parameter("radial_blur_samples",     10)
		_horror_material.set_shader_parameter("center_sharpness",        0.20)
		_horror_material.set_shader_parameter("peripheral_blur_falloff", 1.25)
		_horror_material.set_shader_parameter("desaturation",            0.0)
		_horror_material.set_shader_parameter("focal_point",             Vector2(0.5, 0.5))
		_horror_rect.material = _horror_material
	else:
		push_warning("[EnemyCatchDeath] Horror shader not found – vignette effects skipped.")
	_death_canvas.add_child(_horror_rect)

	# --- Blood flash overlay (crimson bleed-in on bites) ---
	_blood_flash_rect                 = ColorRect.new()
	_blood_flash_rect.name            = "BloodFlashRect"
	_blood_flash_rect.color           = Color(0.50, 0.0, 0.0, 0.0)
	_blood_flash_rect.anchors_preset  = Control.PRESET_FULL_RECT
	_blood_flash_rect.anchor_right    = 1.0
	_blood_flash_rect.anchor_bottom   = 1.0
	_blood_flash_rect.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_blood_flash_rect.grow_vertical   = Control.GROW_DIRECTION_BOTH
	_blood_flash_rect.mouse_filter    = Control.MOUSE_FILTER_IGNORE
	_blood_flash_rect.visible         = false
	_death_canvas.add_child(_blood_flash_rect)

	# --- Blackout overlay ---
	_blackout_rect                 = ColorRect.new()
	_blackout_rect.name            = "BlackoutRect"
	_blackout_rect.color           = Color(0.0, 0.0, 0.0, 0.0)
	_blackout_rect.anchors_preset  = Control.PRESET_FULL_RECT
	_blackout_rect.anchor_right    = 1.0
	_blackout_rect.anchor_bottom   = 1.0
	_blackout_rect.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_blackout_rect.grow_vertical   = Control.GROW_DIRECTION_BOTH
	_blackout_rect.mouse_filter    = Control.MOUSE_FILTER_IGNORE
	_blackout_rect.visible         = false
	_death_canvas.add_child(_blackout_rect)

	# --- Centered Death Screen Composition ("You are dead" + Retry) ---
	var center_wrapper := CenterContainer.new()
	center_wrapper.name            = "DeathCenterWrapper"
	center_wrapper.anchors_preset  = Control.PRESET_FULL_RECT
	center_wrapper.anchor_right    = 1.0
	center_wrapper.anchor_bottom   = 1.0
	center_wrapper.grow_horizontal = Control.GROW_DIRECTION_BOTH
	center_wrapper.grow_vertical   = Control.GROW_DIRECTION_BOTH
	center_wrapper.mouse_filter    = Control.MOUSE_FILTER_IGNORE
	_death_canvas.add_child(center_wrapper)

	_menu_root              = VBoxContainer.new()
	_menu_root.name         = "DeathMenuRoot"
	_menu_root.alignment    = BoxContainer.ALIGNMENT_CENTER
	_menu_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_menu_root.visible      = false
	_menu_root.add_theme_constant_override("separation", 16)
	center_wrapper.add_child(_menu_root)

	# Heading ("You are dead" in Bulletin V1, starting crisp white)
	_death_label                      = Label.new()
	_death_label.name                 = "DeathLabel"
	_death_label.text                 = "You are dead"
	_death_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_death_label.vertical_alignment   = VERTICAL_ALIGNMENT_CENTER
	_death_label.visible              = false

	var label_settings := LabelSettings.new()
	label_settings.font_size  = death_label_font_size
	label_settings.font_color = Color(1.0, 1.0, 1.0, 1.0)
	var death_font: Font = load(DEATH_FONT_PATH) as Font if ResourceLoader.exists(DEATH_FONT_PATH) else null
	if death_font != null:
		label_settings.font = death_font
	_death_label.label_settings = label_settings
	_menu_root.add_child(_death_label)

	# Subtle hairline rule (echoing Main Menu's exit overlay rule)
	_divider_rule                       = ColorRect.new()
	_divider_rule.name                  = "DividerRule"
	_divider_rule.color                 = MENU_RULE_COLOR
	_divider_rule.custom_minimum_size   = Vector2(120.0, 1.0)
	_divider_rule.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_divider_rule.mouse_filter          = Control.MOUSE_FILTER_IGNORE
	_divider_rule.visible               = false
	_menu_root.add_child(_divider_rule)

	# Subtext instruction beneath the divider rule (replaces RETRY button)
	_actions_box              = VBoxContainer.new()
	_actions_box.name         = "ActionsBox"
	_actions_box.alignment    = BoxContainer.ALIGNMENT_CENTER
	_actions_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_actions_box.visible      = false
	_actions_box.add_theme_constant_override("separation", 6)
	_menu_root.add_child(_actions_box)

	var subtext_font: Font = _load_menu_font(1)
	_menu_buttons.clear()
	_menu_indicators.clear()

	var subtext_label := Label.new()
	subtext_label.name                 = "RetrySubtextLabel"
	subtext_label.text                 = "Restart and play it in Godot to retry"
	subtext_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	subtext_label.vertical_alignment   = VERTICAL_ALIGNMENT_CENTER
	subtext_label.mouse_filter         = Control.MOUSE_FILTER_IGNORE
	if subtext_font != null:
		subtext_label.add_theme_font_override("font", subtext_font)
	subtext_label.add_theme_font_size_override("font_size", 14)
	subtext_label.add_theme_color_override("font_color", MENU_INACTIVE_COLOR)
	_actions_box.add_child(subtext_label)

	# UI hover/click audio player matching main_menu.tscn
	if ResourceLoader.exists(UI_CLICK_SOUND_PATH):
		var click_stream: AudioStream = load(UI_CLICK_SOUND_PATH) as AudioStream
		if click_stream != null:
			_hover_audio           = AudioStreamPlayer.new()
			_hover_audio.stream    = click_stream
			_hover_audio.volume_db = -8.0
			add_child(_hover_audio)

	get_tree().root.add_child.call_deferred(_death_canvas)


func _add_death_menu_button(label_text: String, idx: int, menu_font: Font, callback: Callable) -> void:
	var row := HBoxContainer.new()
	row.alignment    = BoxContainer.ALIGNMENT_CENTER
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_theme_constant_override("separation", 14)
	_actions_box.add_child(row)

	var left_bar := ColorRect.new()
	left_bar.color                 = MENU_ACCENT_COLOR
	left_bar.custom_minimum_size   = Vector2(2.0, 22.0)
	left_bar.size_flags_vertical   = Control.SIZE_SHRINK_CENTER
	left_bar.mouse_filter          = Control.MOUSE_FILTER_IGNORE
	left_bar.modulate.a            = 0.0
	row.add_child(left_bar)

	var btn := Button.new()
	btn.text                        = label_text
	btn.flat                        = true
	btn.disabled                    = true
	btn.focus_mode                  = Control.FOCUS_NONE
	btn.mouse_default_cursor_shape  = Control.CURSOR_POINTING_HAND
	btn.custom_minimum_size         = Vector2(180.0, 40.0)
	btn.modulate                    = MENU_INACTIVE_COLOR

	var empty_box := StyleBoxEmpty.new()
	for style_name: String in ["normal", "hover", "pressed", "hover_pressed", "disabled", "focus"]:
		btn.add_theme_stylebox_override(style_name, empty_box)
	for color_name: String in ["font_color", "font_hover_color", "font_focus_color", "font_pressed_color", "font_hover_pressed_color", "font_disabled_color"]:
		btn.add_theme_color_override(color_name, Color.WHITE)
	if menu_font != null:
		btn.add_theme_font_override("font", menu_font)
	btn.add_theme_font_size_override("font_size", 24)

	btn.mouse_entered.connect(_on_menu_button_hovered.bind(btn, idx))
	btn.mouse_exited.connect(_on_menu_button_unhovered.bind(btn))
	btn.pressed.connect(callback)
	row.add_child(btn)

	# Symmetry spacer on the right so the centered text stays visually balanced.
	var right_spacer := Control.new()
	right_spacer.custom_minimum_size = Vector2(2.0, 22.0)
	right_spacer.mouse_filter        = Control.MOUSE_FILTER_IGNORE
	row.add_child(right_spacer)

	_menu_buttons.append(btn)
	_menu_indicators.append(left_bar)


func _load_menu_font(glyph_spacing: int = 3) -> Font:
	if ResourceLoader.exists(MENU_FONT_PATH):
		var base_font: Font = load(MENU_FONT_PATH) as Font
		if base_font != null:
			var varied := FontVariation.new()
			varied.base_font     = base_font
			varied.spacing_glyph = glyph_spacing
			return varied
	if ResourceLoader.exists(DEATH_FONT_PATH):
		return load(DEATH_FONT_PATH) as Font
	return null


## Spawns a subtle temporary OmniLight3D on the camera so Matthias's face
## silhouette and features stay readable even if the flashlight is off.
func _spawn_face_light() -> void:
	if not is_instance_valid(_player_camera):
		return
	_face_light                  = OmniLight3D.new()
	_face_light.name             = "DeathFaceLight"
	_face_light.light_color      = Color(0.84, 0.88, 0.96, 1.0)
	_face_light.light_energy     = 1.35
	_face_light.omni_range       = 2.6
	_face_light.omni_attenuation = 1.35
	_face_light.position         = Vector3(0.0, 0.05, -0.15)
	_player_camera.add_child(_face_light)


func _play_catch_audio() -> void:
	_play_sfx(BASS_DROP_SOUND_PATH, -4.0, 1.0)
	_play_sfx(HEARTBEAT_SOUND_PATH, -8.0, 1.0)
	_play_sfx(CRAWLER_MOVE_SOUND_PATH, -5.0, 1.04)
	_play_sfx(PANTING_SOUND_PATH, -9.0, 0.72)


func _pulse_shock_vignette() -> void:
	if _horror_material == null:
		return
	var pulse_tween: Tween = create_tween()
	pulse_tween.tween_method(
		func(v: float) -> void: _set_horror_param(&"vignette_intensity", v),
		0.26, 0.45, 0.18
	)
	_track_tween(pulse_tween)


func _fade_out_active_audio(duration: float) -> void:
	var fade_tween: Tween = create_tween().set_parallel(true)
	var has_playing: bool = false
	for sfx: AudioStreamPlayer in _sfx_players:
		if is_instance_valid(sfx) and sfx.playing:
			has_playing = true
			fade_tween.tween_property(sfx, "volume_db", -40.0, duration)
	if not has_playing:
		fade_tween.kill()
		return
	fade_tween.finished.connect(func() -> void:
		for sfx: AudioStreamPlayer in _sfx_players:
			if is_instance_valid(sfx) and sfx.playing:
				sfx.stop()
	)
	_track_tween(fade_tween)


# ---------------------------------------------------------------------------
# Helpers
# ---------------------------------------------------------------------------

func _set_enemy_pose(anim_name: StringName, anim_speed: float, blend_seconds: float) -> void:
	if _visual_animator != null and _visual_animator.has_method(&"set_death_pose"):
		_visual_animator.call(&"set_death_pose", anim_name, anim_speed, blend_seconds)
	elif _visual_animator != null and _visual_animator.has_method(&"freeze"):
		_visual_animator.call(&"freeze")


## Produces two asymmetric, irregular head/neck twitches across normalized progress [0..1].
func _evaluate_irregular_twitch(progress: float) -> float:
	var first_snap:  float = _pulse_envelope(progress, 0.34, 0.04, 0.14)
	var second_snap: float = -0.85 * _pulse_envelope(progress, 0.72, 0.035, 0.12)
	return first_snap + second_snap


## Asymmetric attack/decay envelope around `start` in [0..1].
func _pulse_envelope(t: float, start: float, attack: float, decay: float) -> float:
	if t <= start or t >= start + attack + decay:
		return 0.0
	if t < start + attack:
		return clampf((t - start) / maxf(attack, 0.001), 0.0, 1.0)
	var decay_t: float = clampf((t - start - attack) / maxf(decay, 0.001), 0.0, 1.0)
	return pow(1.0 - decay_t, 1.8)


func _cancel_player_tutorial() -> void:
	if is_instance_valid(_player):
		var tutorial: Node = _player.get_node_or_null("FirstChaseSprintTutorial")
		if tutorial != null and tutorial.has_method(&"cancel_tutorial"):
			tutorial.call(&"cancel_tutorial")
	Engine.time_scale = 1.0


func _set_horror_param(param: StringName, value: float) -> void:
	if _horror_material != null:
		_horror_material.set_shader_parameter(param, value)


func _get_shader_float(param: StringName, fallback: float) -> float:
	if _horror_material == null:
		return fallback
	var val: Variant = _horror_material.get_shader_parameter(param)
	if val is float or val is int:
		return float(val)
	return fallback


func _play_sfx(path: String, volume: float = 0.0, pitch: float = 1.0) -> void:
	if not ResourceLoader.exists(path):
		return
	var stream: AudioStream = load(path) as AudioStream
	if stream == null:
		return
	var sfx := AudioStreamPlayer.new()
	sfx.stream      = stream
	sfx.volume_db   = volume
	sfx.pitch_scale = pitch
	add_child(sfx)
	sfx.play()
	_sfx_players.append(sfx)


## Reads the live Skeleton3D head bone height above AnimatedVisual's origin.
func _measure_head_height() -> float:
	if not is_instance_valid(_animated_visual):
		return fallback_head_height
	var skeleton: Skeleton3D = _animated_visual.find_child("Skeleton3D", true, false) as Skeleton3D
	if skeleton == null:
		return fallback_head_height
	for bone_name: String in HEAD_BONE_CANDIDATES:
		var bone_idx: int = skeleton.find_bone(bone_name)
		if bone_idx != -1:
			var head_world: Vector3    = skeleton.to_global(skeleton.get_bone_global_pose(bone_idx).origin)
			var measured_height: float = head_world.y - _animated_visual.global_position.y
			if measured_height > 0.5 and measured_height < 2.5:
				return measured_height
	return fallback_head_height


func _find_player() -> CharacterBody3D:
	if _chase_brain != null and _chase_brain.has_method(&"get_current_target"):
		var target: Node3D = _chase_brain.call(&"get_current_target") as Node3D
		if is_instance_valid(target) and target is CharacterBody3D:
			return target as CharacterBody3D

	for node: Node in get_tree().get_nodes_in_group(&"player"):
		if node is CharacterBody3D and is_instance_valid(node):
			return node as CharacterBody3D

	var scene_root: Node = get_tree().current_scene
	if scene_root != null:
		var named_player: Node = scene_root.find_child("Player", true, false)
		if named_player is CharacterBody3D and is_instance_valid(named_player):
			return named_player as CharacterBody3D

	return null


func _find_player_camera() -> Camera3D:
	if not is_instance_valid(_player):
		return null
	var cam: Camera3D = _player.get_node_or_null(
		"Head/CameraEffectsPivot/Camera"
	) as Camera3D
	if cam != null:
		return cam
	return _find_camera_in(_player)


func _find_camera_in(node: Node) -> Camera3D:
	if node is Camera3D:
		return node as Camera3D
	for child: Node in node.get_children():
		var result: Camera3D = _find_camera_in(child)
		if result != null:
			return result
	return null


func _track_tween(t: Tween) -> void:
	_active_tweens.append(t)


func _kill_active_tweens() -> void:
	for t: Tween in _active_tweens:
		if t != null and t.is_running():
			t.kill()
	_active_tweens.clear()


func _exit_tree() -> void:
	_sequence_running = false
	_menu_ready       = false
	set_process_input(false)
	_kill_active_tweens()
	if _selection_tween != null and _selection_tween.is_running():
		_selection_tween.kill()
	if is_instance_valid(_face_light):
		_face_light.queue_free()
	if is_instance_valid(_death_canvas) and _death_canvas.is_inside_tree():
		_death_canvas.queue_free()
