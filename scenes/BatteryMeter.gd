extends CanvasLayer

@onready var bar1: ColorRect = $TextureProgressBar/HBoxContainer/ColorRect
@onready var bar2: ColorRect = $TextureProgressBar/HBoxContainer/ColorRect2
@onready var bar3: ColorRect = $TextureProgressBar/HBoxContainer/ColorRect3
@onready var spare_label: Label = $SpareLabel

const COLOR_OK := Color("#4f8a5b")    
const COLOR_LOW := Color("#a33a3a")   

var current_battery: float = 100.0
var max_battery: float = 100.0
var player: Node

func _ready() -> void:
	$TextureProgressBar.self_modulate.a = 0.0
	update_bars()

func _process(_delta: float) -> void:
	if player == null:
		player = get_tree().get_first_node_in_group("player")
		visible = false
		return
	visible = player.has_flashlight
	if not visible:
		return
	current_battery = player.current_battery
	max_battery = player.max_battery
	update_bars()

func update_bars() -> void:
	var pct := current_battery / max_battery * 100.0

	var bar1_on := pct > 0.0
	var bar2_on := pct > 33.3
	var bar3_on := pct > 66.6

	bar1.color = COLOR_OK
	bar2.color = COLOR_OK
	bar3.color = COLOR_OK

	bar1.modulate.a = 1.0 if bar1_on else 0.0
	bar2.modulate.a = 1.0 if bar2_on else 0.0
	bar3.modulate.a = 1.0 if bar3_on else 0.0

	# Low battery: last bar blinks red
	if bar1_on and pct <= 33.3:
		bar1.color = COLOR_LOW
		bar1.modulate.a = 0.3 if Engine.get_frames_drawn() % 20 < 10 else 1.0

func set_spares(count: int, max_count: int) -> void:
	spare_label.text = "Spare: %d/%d  [R]" % [count, max_count]
