extends Area3D


func _ready() -> void:
	body_entered.connect(_on_body_entered)


func _on_body_entered(body: Node3D) -> void:
	if not body.is_in_group(&"player") and not body.name.to_lower().contains("player"):
		return
	var root := get_tree().current_scene
	if root == null:
		return
	var seq := root.find_child("BasementSequence", true, false)
	if seq == null:
		for node in root.find_children("*", "", true, false):
			if node.has_method(&"on_room3_entered"):
				seq = node
				break
	if seq != null and seq.has_method(&"on_room3_entered"):
		seq.call(&"on_room3_entered")
