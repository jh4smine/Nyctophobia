extends Node3D

@onready var anim: AnimationPlayer = $AnimationPlayer

func _ready() -> void:
	anim.animation_finished.connect(_on_finished)
	anim.play("enter_house")

func _on_finished(_name: StringName) -> void:
	get_tree().change_scene_to_file("res://levels/main_house_2.tscn")
