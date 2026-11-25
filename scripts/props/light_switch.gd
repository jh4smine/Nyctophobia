extends Area3D

const PROMPT_TEXT := "LEFT CLICK TO TURN ON LIGHT"
const BASEMENT_PROMPT_TEXT := "LEFT CLICK TO OPEN SWITCH"
const SWITCH_TARGET_GROUP := &"wall4_switch_target"
const WALL_SWITCH_GROUP := &"wall_switch_interactions"

@export var is_basement_switch := false

var _near := false
var _used := false
var _wall4_switch_body: StaticBody3D

func _ready() -> void:
	body_entered.connect(_on_enter)
	body_exited.connect(_on_exit)
	if not is_basement_switch:
		add_to_group(WALL_SWITCH_GROUP)
		_register_wall4_switch_target()

func _on_enter(body: Node3D) -> void:
	print("_on_enter: ", body.name, " groups=", body.get_groups())
	if body.is_in_group("player") and not _used:
		_near = true

func _on_exit(body: Node3D) -> void:
	if body.is_in_group("player"):
		_near = false

func should_show_interaction_prompt() -> bool:
	return _near and not _used

func get_interaction_prompt_text() -> String:
	return BASEMENT_PROMPT_TEXT if is_basement_switch else PROMPT_TEXT

func interact() -> void:
	if _used or (is_basement_switch and not _near):
		return
	_used = true
	Captions.clear_task()
	if is_basement_switch:
		var basement := get_tree().current_scene.find_child("BasementSequence", true, false)
		if basement and basement.has_method("on_basement_switch_used"):
			basement.on_basement_switch_used()
	else:
		var intro := get_tree().current_scene.find_child("IntroSequence", true, false)
		if intro:
			intro.turn_on_lights()

func can_interact_from_camera(camera: Camera3D, player_node: Node) -> bool:
	var switch_shape := get_node_or_null("CollisionShape3D") as CollisionShape3D
	if is_basement_switch or _used or not _near or camera == null or switch_shape == null:
		return false
	if camera.global_position.distance_to(switch_shape.global_position) > 2.2:
		return false
	var query := PhysicsRayQueryParameters3D.create(camera.global_position, switch_shape.global_position)
	query.collision_mask = 3
	query.collide_with_areas = true
	query.collide_with_bodies = true
	if player_node is CollisionObject3D:
		query.exclude = [player_node.get_rid()]
	var hit := get_world_3d().direct_space_state.intersect_ray(query)
	return not hit.is_empty() and (hit.get("collider") == _wall4_switch_body or hit.get("collider") == self)

func _register_wall4_switch_target() -> void:
	var room := get_tree().current_scene.find_child("LivingRoom", true, false)
	if room == null:
		return
	var switch_root := room.find_child("lightSwitch_008", true, false)
	if switch_root == null:
		return
	var body := switch_root.get_node_or_null("StaticBody3D") as StaticBody3D
	if body != null:
		_wall4_switch_body = body
		body.add_to_group(SWITCH_TARGET_GROUP)
		body.set_meta("switch_controller", self)
