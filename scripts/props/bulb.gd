extends MeshInstance3D

@onready var light: OmniLight3D = $OmniLight3D
@export var base_energy := 2.0
@export var emission_energy := 3.0
@export var start_on := true

var is_on := true

func _ready():
	var mat := get_active_material(0)
	if mat:
		set_surface_override_material(0, mat.duplicate())
	is_on = start_on
	_apply(1.0 if start_on else 0.0)

func _apply(f: float):
	light.visible = true
	light.light_energy = base_energy * f
	var mat := get_active_material(0) as StandardMaterial3D
	if mat:
		mat.emission_energy_multiplier = emission_energy * f

func set_on(value: bool):
	is_on = value
	_apply(1.0 if value else 0.0)

func toggle():
	set_on(!is_on)

func flicker():
	var t := create_tween()
	for i in 6:
		t.tween_method(_apply, randf(), randf(), 0.05)
	t.tween_callback(func(): _apply(1.0 if is_on else 0.0))
