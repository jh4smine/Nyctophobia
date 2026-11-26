extends Area3D

@export var pickup_prompt: String = "Pick up screwdriver"
@export var collected_caption: String = "Found a screwdriver."

var _collected := false


func _ready() -> void:
	if not body_entered.is_connected(_on_body_entered):
		body_entered.connect(_on_body_entered)


func interact(_interactor: Node = null) -> void:
	_collect()


func _on_body_entered(body: Node) -> void:
	if _collected:
		return
	if body.is_in_group("player"):
		_collect()


func _collect() -> void:
	if _collected:
		return
	_collected = true

	var player := get_tree().get_first_node_in_group("player")
	if player:
		if player.has_method("collect_screwdriver"):
			player.call("collect_screwdriver")
		elif "has_screwdriver" in player:
			player.set("has_screwdriver", true)

	if has_node("/root/Captions"):
		await Captions.show_caption(collected_caption, 1.8)

	queue_free()
