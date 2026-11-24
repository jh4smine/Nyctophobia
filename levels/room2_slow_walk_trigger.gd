extends Area3D

const PLAYER_GROUP: StringName = &"player"
const SLOW_MOVEMENT_ACTION: StringName = &"slow_movement"
const RESPONSE_DELAY_SECONDS: float = 0.55

@onready var _response_delay: Timer = $ResponseDelay
@onready var _collision_shape: CollisionShape3D = $CollisionShape3D

var _player: CharacterBody3D
var _footstep_callable: Callable
var _tutorial_latched: bool = false


func _ready() -> void:
	_footstep_callable = _on_player_audible_footstep
	body_entered.connect(_on_body_entered)
	_response_delay.timeout.connect(_on_response_delay_timeout)
	var player_node: Node = get_tree().get_first_node_in_group(PLAYER_GROUP)
	if player_node is CharacterBody3D:
		_bind_player(player_node as CharacterBody3D)


func _on_body_entered(body: Node3D) -> void:
	if not body.is_in_group(PLAYER_GROUP) or not (body is CharacterBody3D):
		return
	if not body.has_signal(&"audible_footstep"):
		return

	_bind_player(body as CharacterBody3D)


func _bind_player(player: CharacterBody3D) -> void:
	if _player == player:
		return
	_disconnect_footstep_signal()
	_player = player
	if not _player.is_connected(&"audible_footstep", _footstep_callable):
		_player.connect(&"audible_footstep", _footstep_callable)


func _on_player_audible_footstep() -> void:
	if _tutorial_latched or not is_instance_valid(_player):
		return
	if not _is_player_inside_trigger():
		return
	if Input.is_action_pressed(SLOW_MOVEMENT_ACTION):
		return
	if _player.has_method(&"is_slow_walking_active") and bool(
		_player.call(&"is_slow_walking_active")
	):
		return

	_tutorial_latched = true
	_response_delay.start(RESPONSE_DELAY_SECONDS)


func _is_player_inside_trigger() -> bool:
	if overlaps_body(_player):
		return true
	var box_shape := _collision_shape.shape as BoxShape3D
	if box_shape == null:
		return false
	var player_position := _collision_shape.to_local(_player.global_position)
	var half_extents: Vector3 = box_shape.size * 0.5
	return (
		absf(player_position.x) <= half_extents.x
		and absf(player_position.y) <= half_extents.y
		and absf(player_position.z) <= half_extents.z
	)


func _on_response_delay_timeout() -> void:
	if not is_instance_valid(_player):
		return
	var tutorial: Node = _player.get_node_or_null("FirstChaseSprintTutorial")
	if is_instance_valid(tutorial) and tutorial.has_method(&"activate_slow_walk_tutorial"):
		tutorial.call(&"activate_slow_walk_tutorial")


func _disconnect_footstep_signal() -> void:
	if is_instance_valid(_player) and _player.is_connected(&"audible_footstep", _footstep_callable):
		_player.disconnect(&"audible_footstep", _footstep_callable)


func _exit_tree() -> void:
	if is_instance_valid(_response_delay):
		_response_delay.stop()
	_disconnect_footstep_signal()
