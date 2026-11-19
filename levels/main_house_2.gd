extends Node3D

func _on_basement_trigger_body_entered(body: Node3D) -> void:
	if body.name == "Player" or body.is_in_group("player"):
		if $RainAudio.playing:
			$RainAudio.stop()
			$DoorThud.play()


func _on_ambiance_trigger_body_entered(body: Node3D) -> void:
	if body.name == "Player" or body.is_in_group("player"):
		if not $BasementAmbiance.playing:
			$BasementAmbiance.play()
