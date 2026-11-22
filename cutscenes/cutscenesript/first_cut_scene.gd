extends Node3D

@onready var anim: AnimationPlayer = $CutsceneAnimPlayer

func _ready() -> void:
	anim.animation_finished.connect(_on_finished)
	anim.play("camera_cuts")

func _on_finished(_name: StringName) -> void:
	get_tree().change_scene_to_file("res://cutscenes/second_cut_scene.tscn")
