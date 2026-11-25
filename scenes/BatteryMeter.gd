extends CanvasLayer # Change to CanvasLayer if BatteryMeter is a CanvasLayer

# References to your exact 3 bars in the Scene tree
@onready var bar1: ColorRect = $TextureProgressBar/HBoxContainer/ColorRect
@onready var bar2: ColorRect = $TextureProgressBar/HBoxContainer/ColorRect2
@onready var bar3: ColorRect = $TextureProgressBar/HBoxContainer/ColorRect3

@export var max_battery: float = 100.0
@export var drain_rate: float = 10.0 # How fast battery drains per second (10 = 10 seconds total)
@export var flashlight: Node3D # Drag your SpotLight3D (or PointLight2D) here in the Inspector

var current_battery: float = 100.0
var is_flashlight_on: bool = false

func _ready() -> void:
	current_battery = max_battery
	# Hide the underlying TextureProgressBar fill so only your 3 ColorRect bars show
	$TextureProgressBar.self_modulate.a = 0.0
	update_bars()

func _unhandled_input(event: InputEvent) -> void:
	# Press F to toggle the flashlight
	if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_F:
		if current_battery > 0.0:
			toggle_flashlight(!is_flashlight_on)

func _process(delta: float) -> void:
	if is_flashlight_on and current_battery > 0.0:
		current_battery -= drain_rate * delta
		current_battery = max(current_battery, 0.0)
		update_bars()
		
		# Shut off flashlight when battery hits 0
		if current_battery <= 0.0:
			toggle_flashlight(false)

func toggle_flashlight(turn_on: bool) -> void:
	is_flashlight_on = turn_on
	if flashlight:
		flashlight.visible = turn_on

func update_bars() -> void:
	# Show/hide each of the 3 bars based on remaining battery
	bar1.visible = current_battery > 0.0
	bar2.visible = current_battery > 33.3
	bar3.visible = current_battery > 66.6
	
	# Horror effect: Blink red on the last bar when below 33%
	if current_battery > 0.0 and current_battery <= 33.3:
		bar1.color = Color.RED
		bar1.modulate.a = 0.3 if Engine.get_frames_drawn() % 20 < 10 else 1.0
	else:
		bar1.color = Color.GREEN
		bar1.modulate.a = 1.0

# Call this from a battery pickup item to restore 1 bar (33.4%) or full (100.0)
func add_battery(amount: float = 33.4) -> void:
	current_battery = clamp(current_battery + amount, 0.0, max_battery)
	update_bars()
