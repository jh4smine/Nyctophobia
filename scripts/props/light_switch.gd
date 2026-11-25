extends Area3D

const PROMPT_TEXT := "LEFT CLICK TO TURN ON LIGHT"
const BASEMENT_PROMPT_TEXT := "LEFT CLICK TO OPEN SWITCH"
const SWITCH_TARGET_GROUP := &"wall4_switch_target"
const WALL_SWITCH_GROUP := &"wall_switch_interactions"
const BASEMENT_INTERACTION_RANGE: float = 3.0

@export var is_basement_switch := false

var _near := false
var _used := false
var _wall4_switch_body: StaticBody3D

func _ready() -> void:
	body_entered.connect(_on_enter)
	body_exited.connect(_on_exit)
	add_to_group(WALL_SWITCH_GROUP)
	if is_basement_switch:
		_register_basement_target()
	else:
		_register_wall4_switch_target()
	print("switch ready | basement=", is_basement_switch, " groups=", get_groups())

func _on_enter(body: Node3D) -> void:
	print("_on_enter: ", body.name, " groups=", body.get_groups())
	if body.is_in_group("player") and not _used:
		_near = true

func _on_exit(body: Node3D) -> void:
	if body.is_in_group("player"):
		_near = false

func should_show_interaction_prompt() -> bool:
	return not _used and (not is_basement_switch or _is_player_near_switch())

func get_interaction_prompt_text() -> String:
	return BASEMENT_PROMPT_TEXT if is_basement_switch else PROMPT_TEXT

func get_wall4_interaction_point() -> Vector3:
	return _wall4_switch_body.global_position if is_instance_valid(_wall4_switch_body) else global_position

func interact() -> void:
	if _used or (is_basement_switch and not _is_player_near_switch()):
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


func _is_player_near_switch() -> bool:
	var player := get_tree().get_first_node_in_group(&"player") as Node3D
	if not is_instance_valid(player):
		return false
	return player.global_position.distance_to(get_wall4_interaction_point()) <= BASEMENT_INTERACTION_RANGE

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
		add_to_group(SWITCH_TARGET_GROUP)
		set_meta("switch_controller", self)
		body.add_to_group(SWITCH_TARGET_GROUP)
		body.set_meta("switch_controller", self)

func _register_basement_target() -> void:
	var shape_node := find_child("CollisionShape3D", true, false) as CollisionShape3D
	if shape_node == null or shape_node.shape == null:
		push_warning("Basement switch has no CollisionShape3D.")
		return
	var body := StaticBody3D.new()
	body.name = "SwitchHitBody"
	add_child(body)
	body.global_transform = shape_node.global_transform
	var player := get_tree().get_first_node_in_group(&"player") as PhysicsBody3D
	if is_instance_valid(player):
		# Keep the switch ray target while letting the player pass through its hitbox.
		body.add_collision_exception_with(player)
	var hit_shape := CollisionShape3D.new()
	hit_shape.shape = shape_node.shape
	body.add_child(hit_shape)
	_wall4_switch_body = body
	body.add_to_group(SWITCH_TARGET_GROUP)
	body.set_meta("switch_controller", self)
	add_to_group(SWITCH_TARGET_GROUP)
	set_meta("switch_controller", self)
