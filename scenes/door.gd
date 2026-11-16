extends StaticBody3D

signal enemy_passage_ready(enemy_body: CharacterBody3D)
signal enemy_passage_closing(enemy_body: CharacterBody3D)

var toggle = false
var interactable = true

const OPEN_DOOR_SOUND_TRANSMISSION: float = 1.0

@export_range(0.05, 1.0, 0.05) var closed_door_sound_transmission: float = 0.55

@export var animation_player: AnimationPlayer
@onready var _collision_shape: CollisionShape3D = $CollisionShape3D

var _closed_collision_layer: int
var _closed_collision_mask: int
var _enemy_passage_enemies: Array[CharacterBody3D] = []
var _enemy_passage_waiters: Array[CharacterBody3D] = []


func _ready() -> void:
	_closed_collision_layer = collision_layer
	_closed_collision_mask = collision_mask
	add_to_group(&"enemy_openable_door")


func get_sound_transmission() -> float:
	return OPEN_DOOR_SOUND_TRANSMISSION if toggle else closed_door_sound_transmission


## Derive a safe approach range from this instance's actual leaf bounds and the enemy capsule.
func get_enemy_safe_approach_distance(enemy_radius: float) -> float:
	var hinge := get_parent() as Node3D
	var box_shape := _collision_shape.shape as BoxShape3D
	if hinge == null or box_shape == null:
		return enemy_radius

	var swing_radius: float = 0.0
	for x_sign: float in [-1.0, 1.0]:
		for z_sign: float in [-1.0, 1.0]:
			var local_corner := Vector3(
				x_sign * box_shape.size.x * 0.5,
				0.0,
				z_sign * box_shape.size.z * 0.5
			)
			var corner_world: Vector3 = _collision_shape.global_transform * local_corner
			var swing_offset: Vector3 = corner_world - hinge.global_position
			swing_offset.y = 0.0
			swing_radius = maxf(swing_radius, swing_offset.length())
	return swing_radius + enemy_radius * 1.5


## Tests the enemy's horizontal travel corridor against the actual door leaf bounds.
## The door root axes represent the doorway even while its hinge is rotated open.
func is_enemy_in_approach_corridor(
	enemy_position: Vector3,
	travel_direction: Vector3,
	lookahead: float,
	enemy_radius: float,
	enemy_height: float
) -> bool:
	var door_root := get_parent().get_parent() as Node3D
	var box_shape := _collision_shape.shape as BoxShape3D
	if door_root == null or box_shape == null:
		return false

	var direction: Vector3 = travel_direction
	direction.y = 0.0
	if direction.length_squared() <= 0.0001:
		return false
	direction = direction.normalized()

	var doorway_normal: Vector3 = door_root.global_basis.z.normalized()
	var doorway_width_axis: Vector3 = door_root.global_basis.x.normalized()
	if absf(direction.dot(doorway_normal)) < 0.65:
		return false

	var door_center: Vector3 = door_root.global_position
	var to_door: Vector3 = door_center - enemy_position
	to_door.y = 0.0
	var forward_distance: float = to_door.dot(direction)
	if forward_distance <= 0.0 or forward_distance > lookahead + 0.01:
		return false
	if absf(to_door.dot(doorway_width_axis)) > box_shape.size.x * _collision_shape.global_basis.x.length() * 0.5 + enemy_radius:
		return false

	var enemy_center_y: float = enemy_position.y + enemy_height * 0.5
	var door_half_height: float = box_shape.size.y * _collision_shape.global_basis.y.length() * 0.5
	return absf(enemy_center_y - _collision_shape.global_position.y) <= enemy_height * 0.5 + door_half_height


func open_for_enemy(enemy_body: CharacterBody3D) -> void:
	request_enemy_passage(enemy_body)


## Returns true when an already-open door is ready for immediate enemy passage.
## Otherwise, the enemy is queued and notified when the opening animation finishes.
func request_enemy_passage(enemy_body: CharacterBody3D) -> bool:
	if not is_instance_valid(enemy_body):
		return false

	if toggle and interactable:
		_track_enemy_passage(enemy_body)
		return true

	_queue_enemy_passage(enemy_body)
	if interactable and not toggle:
		interact()
	return false


## The movement controller calls this after the enemy has cleared the doorway.
func release_enemy_passage(enemy_body: CharacterBody3D) -> void:
	if not is_instance_valid(enemy_body):
		return
	if _enemy_passage_enemies.has(enemy_body):
		_enemy_passage_enemies.erase(enemy_body)


func interact():
	if not interactable:
		return

	interactable = false
	toggle = !toggle

	if toggle:
		animation_player.play("open")
	else:
		_notify_enemy_passage_closing()
		animation_player.play("close")
		# Disable collision while closing so the leaf cannot trap either character.
		_collision_shape.set_deferred(&"disabled", true)

	await animation_player.animation_finished
	if not toggle:
		_enemy_passage_enemies.clear()
	collision_layer = _closed_collision_layer
	collision_mask = _closed_collision_mask
	_collision_shape.set_deferred(&"disabled", false)
	interactable = true
	if toggle:
		_notify_enemy_passage_ready()
	elif not _enemy_passage_waiters.is_empty():
		# An enemy requested passage while a player-initiated close was underway.
		# Open again only after closing has completed and passage tracking was cleared.
		call_deferred(&"interact")


func _notify_enemy_passage_ready() -> void:
	for index: int in range(_enemy_passage_waiters.size() - 1, -1, -1):
		var enemy_body: CharacterBody3D = _enemy_passage_waiters[index]
		_enemy_passage_waiters.remove_at(index)
		if not is_instance_valid(enemy_body):
			continue
		_track_enemy_passage(enemy_body)
		enemy_passage_ready.emit(enemy_body)


func _queue_enemy_passage(enemy_body: CharacterBody3D) -> void:
	if not _enemy_passage_waiters.has(enemy_body):
		_enemy_passage_waiters.append(enemy_body)


func _notify_enemy_passage_closing() -> void:
	for index: int in range(_enemy_passage_enemies.size() - 1, -1, -1):
		var enemy_body: CharacterBody3D = _enemy_passage_enemies[index]
		if not is_instance_valid(enemy_body):
			_enemy_passage_enemies.remove_at(index)
		else:
			enemy_passage_closing.emit(enemy_body)


func _track_enemy_passage(enemy_body: CharacterBody3D) -> void:
	for index: int in range(_enemy_passage_enemies.size() - 1, -1, -1):
		var registered_enemy: CharacterBody3D = _enemy_passage_enemies[index]
		if not is_instance_valid(registered_enemy):
			_enemy_passage_enemies.remove_at(index)
		elif registered_enemy == enemy_body:
			return

	_enemy_passage_enemies.append(enemy_body)
