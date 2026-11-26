extends Node3D

@onready var anim: AnimationPlayer = $AnimationPlayer
const CUTSCENE_SKIP_PROMPT = preload("res://cutscenes/cutscene_skip_prompt.gd")

var _skip_prompt: Node

func _ready() -> void:
	_skip_prompt = CUTSCENE_SKIP_PROMPT.new()
	add_child(_skip_prompt)
	_skip_prompt.setup(anim, "res://levels/main_house_2.tscn")
	anim.animation_finished.connect(_on_finished)
	anim.play("enter_house")

func _on_finished(_name: StringName) -> void:
	if _skip_prompt.is_transitioning():
		return
	await SceneTransition.change_scene_with_fade(
		"res://levels/main_house_2.tscn",
		false,
		false
	)
