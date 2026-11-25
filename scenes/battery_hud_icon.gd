extends Control

@export_range(0.0, 1.0, 0.01) var battery_ratio: float = 1.0
@export var low_battery: bool = false

const COLOR_NORMAL := Color("#9aaab4")
const COLOR_WARNING := Color("#bb7950")


func _draw() -> void:
	var color := COLOR_WARNING if low_battery else COLOR_NORMAL
	var icon_size := size
	var terminal_width := maxf(3.0, icon_size.x * 0.14)
	var body := Rect2(1.0, icon_size.y * 0.2, icon_size.x - terminal_width - 3.0, icon_size.y * 0.6)
	var inner := Rect2(body.position + Vector2(3.0, 3.0), body.size - Vector2(6.0, 6.0))
	var fill_width := inner.size.x * clampf(battery_ratio, 0.0, 1.0)

	draw_rect(body, color, false, 1.6, true)
	draw_rect(
		Rect2(body.end.x + 1.0, icon_size.y * 0.38, terminal_width - 1.0, icon_size.y * 0.24),
		color,
		true
	)
	if fill_width > 0.0:
		draw_rect(Rect2(inner.position, Vector2(fill_width, inner.size.y)), color, true)
