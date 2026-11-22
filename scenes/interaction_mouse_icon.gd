extends Control

const ICON_COLOR := Color(0.82, 0.82, 0.8, 1.0)
const LEFT_BUTTON_COLOR := Color(0.92, 0.92, 0.9, 1.0)


func _draw() -> void:
	var offset := Vector2((size.x - 16.0) * 0.5, (size.y - 28.0) * 0.5)
	var outline := PackedVector2Array([
		Vector2(8.0, 1.0), Vector2(11.0, 2.0), Vector2(13.0, 5.0),
		Vector2(14.0, 9.0), Vector2(14.0, 20.0), Vector2(13.0, 24.0),
		Vector2(11.0, 26.0), Vector2(8.0, 27.0), Vector2(5.0, 26.0),
		Vector2(3.0, 24.0), Vector2(2.0, 20.0), Vector2(2.0, 9.0),
		Vector2(3.0, 5.0), Vector2(5.0, 2.0), Vector2(8.0, 1.0)
	])
	for index in range(outline.size()):
		outline[index] += offset

	draw_colored_polygon(PackedVector2Array([
		offset + Vector2(5.0, 4.0), offset + Vector2(8.0, 3.0),
		offset + Vector2(8.0, 10.0), offset + Vector2(3.5, 10.0),
		offset + Vector2(3.5, 8.0), offset + Vector2(4.0, 5.5)
	]), Color(ICON_COLOR.r, ICON_COLOR.g, ICON_COLOR.b, 0.24))
	draw_polyline(outline, ICON_COLOR, 1.5, true)
	draw_line(offset + Vector2(8.0, 3.0), offset + Vector2(8.0, 10.0), LEFT_BUTTON_COLOR, 1.5, true)
	draw_line(offset + Vector2(3.5, 11.0), offset + Vector2(12.5, 11.0), ICON_COLOR, 1.2, true)
