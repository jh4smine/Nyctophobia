extends Node3D

@onready var anim: AnimationPlayer = $CutsceneAnimPlayer
const CUTSCENE_SKIP_PROMPT = preload("res://cutscenes/cutscene_skip_prompt.gd")

var _skip_prompt: Node

func _ready() -> void:
	_skip_prompt = CUTSCENE_SKIP_PROMPT.new()
	add_child(_skip_prompt)
	_skip_prompt.setup(anim, "res://cutscenes/second_cut_scene.tscn", 2.0)
	anim.animation_finished.connect(_on_finished)
	anim.play("camera_cuts")

func _on_finished(_name: StringName) -> void:
	if _skip_prompt.is_transitioning():
		return
	get_tree().change_scene_to_file("res://cutscenes/second_cut_scene.tscn")
