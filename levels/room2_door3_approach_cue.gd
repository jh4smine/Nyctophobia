extends Area3D

const PLAYER_GROUP: StringName = &"player"

@onready var _beyond_door_sound: AudioStreamPlayer3D = $BeyondDoorSound

var _cue_latched: bool = false


func _ready() -> void:
	body_entered.connect(_on_body_entered)


func _on_body_entered(body: Node3D) -> void:
	if _cue_latched or not body.is_in_group(PLAYER_GROUP):
		return
	_cue_latched = true
	_beyond_door_sound.play()


func _exit_tree() -> void:
	if is_instance_valid(_beyond_door_sound):
		_beyond_door_sound.stop()
