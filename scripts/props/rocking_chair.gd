extends Node3D

@onready var trigger: Area3D = $"../RockTrigger"
@export var start_delay := 5.0
@export var rock_duration := 9.0       
@export var rock_axis := Vector3.RIGHT
@export var max_angle_deg := 8.0
@export var swing_time := 0.9
@onready var creak: AudioStreamPlayer3D = $Creak

var base_basis: Basis
var current_angle := 0.0
var rocking := false
var triggered := false


func _ready() -> void:
	base_basis = transform.basis
	if trigger:
		trigger.body_entered.connect(_on_trigger_body_entered)


func _on_trigger_body_entered(body: Node3D) -> void:
	if triggered:
		return
	if body.name == "Player" or body.is_in_group("player"):
		triggered = true
		await get_tree().create_timer(start_delay).timeout
		start_rocking()
		await get_tree().create_timer(rock_duration).timeout
		stop_rocking()


func start_rocking() -> void:
	if rocking:
		return
	rocking = true
	_rock()


func stop_rocking() -> void:
	rocking = false


func _set_angle(angle: float) -> void:
	current_angle = angle
	transform.basis = base_basis * Basis(rock_axis.normalized(), angle)


func _rock() -> void:
	var dir := 1.0
	while rocking:
		var tw := create_tween().set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
		tw.tween_method(_set_angle, current_angle, dir * deg_to_rad(max_angle_deg), swing_time)
		await tw.finished
		if rocking and creak and not creak.playing:
			creak.play()
		dir = -dir

	# Smoothly settle back to resting position (0 degrees) and stop sound
	var settle_tw := create_tween().set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	settle_tw.tween_method(_set_angle, current_angle, 0.0, swing_time)
	await settle_tw.finished
	if creak:
		creak.stop()
