extends Node3D

@onready var rain_audio = $RainAudio
@onready var door_thud = $DoorThud
@onready var basement_ambiance = $BasementAmbiance

var basement_entered := false

func _is_player(body: Node3D) -> bool:
	return body.name == "Player" or body.is_in_group("player")

func _on_basement_trigger_body_entered(body: Node3D) -> void:
	if basement_entered or not _is_player(body):
		return
	basement_entered = true
	rain_audio.stop()
	door_thud.play()
	get_tree().call_group("lightning", "muffle")

func _on_ambiance_trigger_body_entered(body: Node3D) -> void:
	if not _is_player(body):
		return
	if not basement_ambiance.playing:
		basement_ambiance.play()
