extends Node3D

@export var open_offset := Vector3(0, 0, 0.35)
@export var open_time := 0.4
@export var open_sound: AudioStream
@export var close_sound: AudioStream

var is_open := false
var _closed_pos: Vector3
var _tween: Tween
var _sfx := AudioStreamPlayer3D.new()
var _player_near := false

func _ready() -> void:
	_closed_pos = position
	add_child(_sfx)
	var area := Area3D.new()
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(1.5, 1.5, 1.5)
	shape.shape = box
	area.add_child(shape)
	add_child(area)
	area.body_entered.connect(func(b): if b.is_in_group("player"): _player_near = true)
	area.body_exited.connect(func(b): if b.is_in_group("player"): _player_near = false)

func _unhandled_input(event: InputEvent) -> void:
	if _player_near and event.is_action_pressed("interact"):
		interact()

func interact() -> void:
	is_open = not is_open
	if _tween:
		_tween.kill()
	var target := _closed_pos + (open_offset if is_open else Vector3.ZERO)
	_tween = create_tween().set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	_tween.tween_property(self, "position", target, open_time)
	_sfx.stream = open_sound if is_open else close_sound
	if _sfx.stream:
		_sfx.play()
