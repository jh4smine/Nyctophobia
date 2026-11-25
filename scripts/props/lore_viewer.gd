extends CanvasLayer

@onready var drawing_image: TextureRect = $DrawingImage
@onready var caption_label: Label = $CaptionLabel
var is_open: bool = false

func _ready() -> void:
	visible = false

func open_lore(texture: Texture2D, caption: String = "") -> void:
	drawing_image.texture = texture
	if caption_label != null:
		caption_label.text = caption
		caption_label.visible = not caption.is_empty()
	visible = true
	is_open = true
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE

func close_lore() -> void:
	visible = false
	is_open = false
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED

func _unhandled_input(event: InputEvent) -> void:
	if not is_open:
		return
	if event.is_action_pressed("interact") or event.is_action_pressed("ui_cancel") or (event is InputEventMouseButton and event.pressed):
		close_lore()
		get_viewport().set_input_as_handled()
