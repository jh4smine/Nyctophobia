extends StaticBody3D

const INTERACTION_PROMPT := "LEFT CLICK TO CHECK FUSE"

var _checked := false


func should_show_interaction_prompt() -> bool:
	return not _checked


func get_interaction_prompt_text() -> String:
	return INTERACTION_PROMPT


func interact() -> void:
	if _checked:
		return
	_checked = true
	var ancestor: Node = self
	while ancestor != null:
		if ancestor.has_method(&"on_fuse_checked"):
			ancestor.call(&"on_fuse_checked")
			return
		ancestor = ancestor.get_parent()
