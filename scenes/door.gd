extends StaticBody3D

var toggle = false
var interactable = true

const OPEN_DOOR_SOUND_TRANSMISSION: float = 1.0

@export_range(0.05, 1.0, 0.05) var closed_door_sound_transmission: float = 0.55

@export var animation_player: AnimationPlayer
@onready var _collision_shape: CollisionShape3D = $CollisionShape3D

var _closed_collision_layer: int
var _closed_collision_mask: int
var _enemy_collision_exceptions: Array[PhysicsBody3D] = []


func _ready() -> void:
	_closed_collision_layer = collision_layer
	_closed_collision_mask = collision_mask


func get_sound_transmission() -> float:
	return OPEN_DOOR_SOUND_TRANSMISSION if toggle else closed_door_sound_transmission


func open_for_enemy(enemy_body: CharacterBody3D) -> void:
	if not is_instance_valid(enemy_body):
		return

	if toggle:
		_add_enemy_collision_exception(enemy_body)
	elif interactable:
		_add_enemy_collision_exception(enemy_body)
		interact()


func interact():
	if not interactable:
		return

	interactable = false
	toggle = !toggle

	if toggle:
		animation_player.play("open")
	else:
		animation_player.play("close")
		# Disable collision while closing so the leaf cannot trap either character.
		_collision_shape.set_deferred(&"disabled", true)

	await animation_player.animation_finished
	if not toggle:
		_remove_enemy_collision_exceptions()
	# Keep the rotated door leaf collidable when open. Its collision shape follows
	# the hinge, so the player can pass through the clear doorway without walking
	# through the visible leaf.
	collision_layer = _closed_collision_layer
	collision_mask = _closed_collision_mask
	_collision_shape.set_deferred(&"disabled", false)
	interactable = true


func _add_enemy_collision_exception(enemy_body: CharacterBody3D) -> void:
	for index: int in range(_enemy_collision_exceptions.size() - 1, -1, -1):
		var registered_enemy: PhysicsBody3D = _enemy_collision_exceptions[index]
		if not is_instance_valid(registered_enemy):
			_enemy_collision_exceptions.remove_at(index)
		elif registered_enemy == enemy_body:
			return

	add_collision_exception_with(enemy_body)
	_enemy_collision_exceptions.append(enemy_body)


func _remove_enemy_collision_exceptions() -> void:
	for enemy_body: PhysicsBody3D in _enemy_collision_exceptions:
		if is_instance_valid(enemy_body):
			remove_collision_exception_with(enemy_body)
	_enemy_collision_exceptions.clear()
