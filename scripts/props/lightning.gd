extends OmniLight3D

signal strike_started

@export var min_wait := 6.0
@export var max_wait := 18.0
@export var thunder_delay_min := 0.0
@export var thunder_delay_max := 0.3
@onready var thunder_sound: AudioStreamPlayer = $Thunder

var peak_energy := 3.0
var muffled := false

func _ready() -> void:
	add_to_group("lightning")
	peak_energy = light_energy   
	light_energy = 0.0
	_loop()

func _loop() -> void:
	while true:
		await get_tree().create_timer(randf_range(min_wait, max_wait)).timeout
		await _strike()

func _strike() -> void:
	strike_started.emit()
	if muffled:
		_play_thunder(randf_range(thunder_delay_min, thunder_delay_max))
		return
	for i in randi_range(2, 4):
		light_energy = peak_energy * randf_range(0.6, 1.2)
		await get_tree().create_timer(randf_range(0.03, 0.08)).timeout
		light_energy = peak_energy * randf_range(0.0, 0.3)
		await get_tree().create_timer(randf_range(0.04, 0.12)).timeout
	var tw := create_tween()
	tw.tween_property(self, "light_energy", 0.0, randf_range(0.15, 0.35))
	_play_thunder(randf_range(thunder_delay_min, thunder_delay_max))

func _play_thunder(delay: float) -> void:
	await get_tree().create_timer(delay).timeout
	if thunder_sound:
		thunder_sound.play(1.0)

func muffle() -> void:
	muffled = true
	thunder_sound.volume_db = -25.0
