extends Area3D

@export var is_basement_switch := false

var _near := false
var _used := false

func _ready() -> void:
	body_entered.connect(_on_enter)
	body_exited.connect(_on_exit)

func _on_enter(body: Node3D) -> void:
	print("_on_enter: ", body.name, " groups=", body.get_groups())
	if body.is_in_group("player") and not _used:
		_near = true
		Captions.show_caption("[Left Click] Switch on the light", 3.0, 0.02)

func _on_exit(body: Node3D) -> void:
	if body.is_in_group("player"):
		_near = false

func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("interact"):
		print("interact pressed | _near=", _near, " _used=", _used, " is_basement_switch=", is_basement_switch)
	if _near and not _used and event.is_action_pressed("interact"):
		_used = true
		if is_basement_switch:
			print("Basement switch triggered!")
			var basement := get_tree().current_scene.find_child("BasementSequence", true, false)
			if basement and basement.has_method("on_basement_switch_used"):
				basement.on_basement_switch_used()
		else:
			var intro := get_tree().current_scene.find_child("IntroSequence", true, false)
			if intro:
				intro.turn_on_lights()
