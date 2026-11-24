extends Area3D

var _near := false
var _used := false

func _ready() -> void:
	body_entered.connect(_on_enter)
	body_exited.connect(_on_exit)

func _on_enter(body: Node3D) -> void:
	if body.is_in_group("player") and not _used:
		_near = true
		Captions.show_caption("[Left Click] Switch on the light", 3.0, 0.02)

func _on_exit(body: Node3D) -> void:
	if body.is_in_group("player"):
		_near = false

func _unhandled_input(event: InputEvent) -> void:
	if _near and not _used and event.is_action_pressed("interact"):
		_used = true
		var intro := get_tree().current_scene.find_child("IntroSequence", true, false)
		if intro:
			intro.turn_on_lights()
