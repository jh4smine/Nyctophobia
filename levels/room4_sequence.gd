extends Node3D

@onready var blackout_trigger: Area3D = $BlackoutTrigger
@onready var blackout_sound: AudioStreamPlayer = $BlackoutSound

var _blackout_started := false
var _fuse_checked := false
var _room4_entered := false


func _ready() -> void:
	blackout_trigger.body_entered.connect(_on_blackout_trigger_body_entered)


func _on_blackout_trigger_body_entered(body: Node3D) -> void:
	if body.is_in_group(&"player"):
		_enter_room4()


func _enter_room4() -> void:
	if _room4_entered:
		return
	_room4_entered = true
	_start_blackout()
	await Captions.show_caption("Sh*t, I have to fix the fuse quickly.", 2.2)
	Captions.show_task("Find the fuse", "Watch out for the enemy")


func on_fuse_checked() -> void:
	if _fuse_checked:
		return
	_fuse_checked = true
	_start_blackout()
	Captions.show_caption("The fuse is stuck. I need a tool to open it.", 2.2)
	Captions.show_task("Task: Find a tool")


func _start_blackout() -> void:
	if _blackout_started:
		return
	_blackout_started = true
	if is_instance_valid(blackout_sound):
		blackout_sound.play()
	_turn_off_house_lights()


func _turn_off_house_lights() -> void:
	var active_scene := get_tree().current_scene
	if active_scene == null:
		return

	var player := get_tree().get_first_node_in_group(&"player")
	var player_flashlight: Light3D
	if is_instance_valid(player) and player.has_method(&"get_flashlight_light"):
		player_flashlight = player.call(&"get_flashlight_light") as Light3D

	for node: Node in active_scene.find_children("*", "Light3D", true, false):
		var light := node as Light3D
		if light == null or light == player_flashlight:
			continue
		light.visible = false
		light.light_energy = 0.0

	var world_environment := active_scene.find_child("WorldEnvironment", true, false) as WorldEnvironment
	if world_environment == null or world_environment.environment == null:
		return

	# Give the active level its own runtime environment so the outage does not
	# mutate a shared imported Environment resource.
	var dark_environment := world_environment.environment.duplicate(true) as Environment
	if dark_environment == null:
		return
	dark_environment.ambient_light_energy = 0.0
	dark_environment.ambient_light_sky_contribution = 0.0
	world_environment.environment = dark_environment
